import Cocoa
import SQLite3

typealias Dict = [String: Any]
let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions")
let home = FileManager.default.homeDirectoryForCurrentUser
let logs = home.appendingPathComponent("Library/Logs/com.openai.codex")
let fm = FileManager.default
func latest(_ dir: URL, _ depth: Int) -> [URL] {
  guard localInput(dir, directory: true) != nil else { return [] }
  let files =
    (try? fm.contentsOfDirectory(
      at: dir, includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles
    )) ?? []
  if depth == 0 {
    func date(_ u: URL) -> Date {
      (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
        ?? .distantPast
    }
    return files.filter { $0.pathExtension == "log" && $0.lastPathComponent.contains("-t0-") }
      .sorted { date($0) < date($1) }.suffix(16).map { $0 }
  }
  for d in files.filter({ Int($0.lastPathComponent) != nil }).sorted(by: { $0.path > $1.path })
    .prefix(2)
  {
    let u = latest(d, depth - 1)
    if !u.isEmpty { return u }
  }
  return []
}
var offsets = [URL: UInt64]()
var route = ""
var buffers = [URL: Data]()
var stamp = ""
var candidates = [URL]()
var scanAfter = Date.distantPast
let routeMarker = Data("received browser sidebar owner sync ".utf8)
// URL resource values may be cached across appends in the same run loop.
func byteCount(_ url: URL) -> Int? {
  var info = stat()
  guard fstatat(AT_FDCWD, url.path, &info, AT_SYMLINK_NOFOLLOW_ANY) == 0, info.st_uid == getuid(),
    info.st_mode & S_IFMT == S_IFREG
  else { return nil }
  return Int(info.st_size)
}
func poll() {
  // Discover rotated files periodically, then read only newly appended bytes.
  if Date() >= scanAfter {
    candidates = latest(logs, 3)
    scanAfter = Date().addingTimeInterval(6)
    offsets = offsets.filter { candidates.contains($0.key) }
    buffers = buffers.filter { candidates.contains($0.key) }
  }
  for u in candidates {
    if let bytes = byteCount(u),
      UInt64(bytes) == offsets[u]
    {
      continue
    }
    var offset = offsets[u] ?? 0
    var pending = buffers[u] ?? Data()
    guard let f = localInput(u) else { continue }
    defer { try? f.close() }
    let end = (try? f.seekToEnd()) ?? 0
    if end < offset {
      offset = 0
      pending = Data()
    }
    guard end > offset else { continue }
    try? f.seek(toOffset: offset)
    let block = f.readData(ofLength: Int(min(end - offset, 1_048_576)))
    offset += UInt64(block.count)
    pending.append(block)
    // Skip unrelated log entries without allocating a slice for every line.
    guard let newline = pending.lastIndex(of: 10) else {
      buffers[u] = Data(pending.suffix(32768))
      offsets[u] = offset
      continue
    }
    buffers[u] = Data(pending[(newline + 1)...].suffix(32768))
    offsets[u] = offset
    var start = pending.startIndex
    while start < newline,
      let hit = pending.range(of: routeMarker, options: [], in: start..<(newline + 1))
    {
      let lower = pending[start..<hit.lowerBound].lastIndex(of: 10).map { $0 + 1 } ?? start
      guard let upper = pending[hit.upperBound...].firstIndex(of: 10) else { break }
      start = upper + 1
      let line = pending[lower..<upper]
      let s = String(decoding: line, as: UTF8.self)
      guard let r = s.range(of: " ownerRoutePath="),
        let path = s[r.upperBound...].split(separator: " ").first
      else { continue }
      let time = String(s.prefix(24))
      guard time >= stamp else { continue }
      stamp = time
      route = path.hasPrefix("/local/") ? String(path.dropFirst(7).prefix(36)) : ""
      if UUID(uuidString: route) == nil { route = "" }

    }
  }
}
struct Chat { let id: String, name: String, url: URL }
var chats = [Chat]()
var aliases = [String: Int]()
func alias(_ id: String) -> String {
  if aliases[id] == nil { aliases[id] = aliases.count + 1 }
  return tr("对话", "Chat") + " " + String(format: "%02d", aliases[id]!)
}
var masked: Bool { prefs.bool(forKey: "hideTitles") }
func catalog() {
  chats = []
  let dbURL = home.appendingPathComponent(".codex/state_5.sqlite")
  guard localInput(dbURL) != nil else { return }
  let titleSQL = masked ? "NULL" : "substr(title,1,60)"
  var db: OpaquePointer?
  var stmt: OpaquePointer?
  defer {
    sqlite3_finalize(stmt)
    sqlite3_close(db)
  }
  guard
    sqlite3_open_v2(
      home.path + "/.codex/state_5.sqlite", &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOFOLLOW, nil)
      == SQLITE_OK,
    sqlite3_prepare_v2(
      db,
      "SELECT id,rollout_path,\(titleSQL) FROM threads WHERE archived=0 AND source='vscode' ORDER BY updated_at DESC",
      -1, &stmt, nil) == SQLITE_OK
  else { return }
  var names = [String: String]()
  if !masked, let handle = localInput(home.appendingPathComponent(".codex/session_index.jsonl")),
    let data = try? handle.readToEnd()
  {
    for row in data.split(separator: 10) {
      if let o = try? JSONSerialization.jsonObject(with: row) as? Dict, let id = o["id"] as? String,
        let name = o["thread_name"] as? String, !name.isEmpty
      {
        names[id] = name
      }
    }
  }
  var result = [Chat]()
  func field(_ i: Int32) -> String {
    sqlite3_column_text(stmt, i).map { String(cString: $0) } ?? ""
  }
  while sqlite3_step(stmt) == SQLITE_ROW {
    let id = field(0)
    let url = URL(fileURLWithPath: field(1))
    guard validSession(url, id: id, base: root) else { continue }
    if masked {
      result.append(Chat(id: id, name: alias(id), url: url))
      continue
    }
    let title = (names[id] ?? field(2)).components(separatedBy: .newlines).joined(separator: " ")
    result.append(
      Chat(id: id, name: title.isEmpty ? tr("未命名对话", "Untitled chat") : title, url: url))
  }
  chats = result
}
var file = root.appendingPathComponent("unknown")
let smoke = CommandLine.arguments.contains("--smoke")
let prefs = smoke ? UserDefaults(suiteName: "ContextRing.Smoke")! : UserDefaults.standard
let systemEnglish = !(Locale.preferredLanguages.first ?? "en").hasPrefix("zh")
func tr(_ zh: String, _ en: String) -> String {
  switch prefs.string(forKey: "uiLanguage") {
  case "zh": return zh
  case "en": return en
  default: return systemEnglish ? en : zh
  }
}
func shortName(_ name: String) -> String {
  let font = NSFont.menuFont(ofSize: 0)
  func width(_ t: String) -> CGFloat { t.size(withAttributes: [.font: font]).width }
  let t = name.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
  if width(t) <= 202 { return t }
  var tail = String(t.suffix(4))
  while !tail.isEmpty && width("…" + tail) > 92 { tail.removeFirst() }
  var head = ""
  for ch in t.prefix(60) {
    if width(head + String(ch) + "…" + tail) > 202 { break }
    head.append(ch)
  }
  return head + "…" + tail
}
func usable(_ box: NSRect, _ w: CGFloat) -> NSRect {
  let x = box.minX + 12
  let y = box.minY + 12
  return NSMakeRect(x, y, max(1, box.width - w - 24), max(1, box.height - 80))
}
func safe(_ point: NSPoint, _ box: NSRect, _ w: CGFloat) -> NSPoint {
  let r = usable(box, w)
  let x = min(r.maxX, max(r.minX, point.x))
  let floor = x + w > box.midX - 60 ? min(r.maxY, box.minY + 208) : r.minY
  return NSPoint(x: x, y: min(r.maxY, max(floor, point.y)))
}
func hostBounds() -> NSRect {
  let base = NSScreen.main?.visibleFrame ?? NSMakeRect(0, 0, 1200, 800)
  guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
    let top = NSScreen.screens.first?.frame.maxY,
    let list = CGWindowListCopyWindowInfo(
      [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [Dict]
  else { return base }
  for row in list {
    guard row[kCGWindowOwnerPID as String] as? Int32 == pid,
      row[kCGWindowLayer as String] as? Int == 0,
      let data = row[kCGWindowBounds as String] as? [String: Any],
      let b = CGRect(dictionaryRepresentation: data as CFDictionary), b.width > 345, b.height > 290
    else { continue }
    let rect = NSMakeRect(b.minX, top - b.maxY, b.width, b.height)
    if let best = NSScreen.screens.map({ rect.intersection($0.visibleFrame) }).max(by: {
      $0.width * $0.height < $1.width * $1.height
    }), best.width > 320, best.height > 250 {
      return best
    }
  }
  return base
}
if CommandLine.arguments.contains("--check") {

  let test = NSMakeRect(81, 60, 1024, 720)
  for w: CGFloat in [58, 232] {
    let p = safe(.zero, test, w)
    precondition(p.y == 72)
    let q = safe(NSPoint(x: 2000, y: 0), test, w)
    precondition(q.y == 268 && q.x + w == test.maxX - 12)
  }
  for t in [String(repeating: "超长标题W", count: 50)] {
    precondition(
      shortName(t).size(withAttributes: [.font: NSFont.menuFont(ofSize: 0)]).width <= 203)
  }
  print("layout OK")
  let tmp = testTemp.appendingPathComponent(UUID().uuidString)
  let id = UUID().uuidString
  let record =
    "2026-01-01T00:00:00.000Z received browser sidebar owner sync ownerRoutePath=/local/" + id
  try Data(("ignored\n" + record).utf8).write(to: tmp)
  candidates = [tmp]
  scanAfter = .distantFuture
  poll()
  precondition(route.isEmpty)
  try Data(("ignored\n" + record + "\n").utf8).write(to: tmp)
  poll()
  precondition(
    route == id,
    "route=\(route) expected=\(id) offset=\(offsets[tmp] ?? 0) buffer=\(buffers[tmp]?.count ?? 0)")
  try fm.removeItem(at: tmp)
  print("route OK")
  testActivity()
  try testReader()
  try checkLocalFiles()
  exit(0)
}
let app = NSApplication.shared
if !smoke, let id = Bundle.main.bundleIdentifier,
  NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: {
    $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
  })
{
  exit(0)
}
let meterPanel = NSPanel(
  contentRect: NSMakeRect(0, 0, 254, 56), styleMask: [.borderless, .nonactivatingPanel],
  backing: .buffered, defer: false)
class Ring: NSView {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  var size: Int = -1
  var pct: Double = 0
  var note = tr("等待记录", "Waiting for data")
  var label = tr("上下文", "Context")
  var mini = prefs.bool(forKey: "mini")
  var anchor: NSPoint? = nil
  var origin = NSPoint.zero
  var moved = false
  var box = NSRect.zero
  var menuOpen = false
  func place(_ frame: NSRect) {
    box = frame
    let w: CGFloat = mini ? 58 : 232
    let r = usable(frame, w)
    let x = (prefs.object(forKey: "rx") as? Double) ?? 1
    let y = (prefs.object(forKey: "ry") as? Double) ?? 0
    let p = safe(NSPoint(x: r.minX + x * r.width, y: r.minY + y * r.height), frame, w)
    let target = NSRect(origin: p, size: NSSize(width: w, height: 56))
    if meterPanel.frame != target {
      let resized = meterPanel.frame.size != target.size
      meterPanel.setFrame(target, display: true)
      if resized { meterPanel.invalidateShadow() }
    }
    needsDisplay = true
  }
  override func mouseDown(with e: NSEvent) {
    if e.modifierFlags.contains(.control) {
      rightMouseDown(with: e)
      return
    }
    anchor = NSEvent.mouseLocation
    origin = meterPanel.frame.origin
    moved = false
  }
  override func mouseDragged(with e: NSEvent) {
    guard let a = anchor else { return }
    let m = NSEvent.mouseLocation
    if !moved && hypot(m.x - a.x, m.y - a.y) < 4 { return }
    moved = true
    meterPanel.setFrameOrigin(NSPoint(x: origin.x + m.x - a.x, y: origin.y + m.y - a.y))
  }
  override func mouseUp(with e: NSEvent) {
    guard anchor != nil else { return }
    anchor = nil
    if moved {
      let r = usable(box, bounds.width)
      let p = safe(meterPanel.frame.origin, box, bounds.width)
      prefs.set((p.x - r.minX) / r.width, forKey: "rx")
      prefs.set((p.y - r.minY) / r.height, forKey: "ry")
    } else {
      toggleMini()
    }
    place(box)
  }
  @objc func toggleMini() {
    mini.toggle()
    prefs.set(mini, forKey: "mini")
    place(box)
  }
  @objc func resetPosition() {
    prefs.removeObject(forKey: "rx")
    prefs.removeObject(forKey: "ry")
    place(box)
  }

  let reader = Reader()
  var summaryReader: Reader?
  var detect: Bool { prefs.bool(forKey: "skillHints") }
  var statsEnabled: Bool { prefs.bool(forKey: "usageStats") }
  @objc func option(_ sender: NSMenuItem) {
    guard let key = sender.representedObject as? String else { return }
    prefs.set(!prefs.bool(forKey: key), forKey: key)
    switch key {
    case "hideTitles":
      chats = []
      label = ""
      toolTip = nil
      status?.button?.toolTip = nil
      nextLoad = .distantPast
      size = -1
      needsDisplay = true
      if !smoke { update() }
    case "skillHints":
      helpers = []
      nextDiscovery = .distantPast
      discover()
      syncStatus()
      needsDisplay = true
    case "usageStats":
      summaryReader?.cancel()
      summaryReader = nil
      days = [:]
      loaded = false
      scanning = false
    default: break
    }
  }
  func privacyMenu(_ menu: NSMenu) {
    let choices = NSMenu()
    menu.addItem(withTitle: tr("隐私与数据", "Privacy & Data"), action: nil, keyEquivalent: "").submenu =
      choices
    for (key, title, on) in [
      ("hideTitles", tr("隐私模式 · 隐藏标题", "Privacy mode · Hide titles"), masked),
      ("skillHints", tr("检测本地 Skill", "Detect local skills"), detect),
      ("usageStats", tr("跨对话用量统计", "Cross-chat usage"), statsEnabled),
    ] {
      let item = choices.addItem(withTitle: title, action: #selector(option(_:)), keyEquivalent: "")
      item.target = self
      item.representedObject = key
      item.state = on ? .on : .off
    }
  }
  var activity = Activity()
  var days = [Date: Int]()
  var scanning = false
  var loaded = false
  var nextSummary = Date.distantPast
  var status: NSStatusItem?
  var warning: Int { prefs.object(forKey: "warning") as? Int ?? 75 }
  var danger: Int { prefs.object(forKey: "danger") as? Int ?? 90 }
  var near: Bool { (activity.estimate ?? 999) <= 3 }
  var percent: Int { pct < 0 ? -1 : Int((pct * 100).nextUp) }
  var level: Int { percent < 0 ? -1 : percent >= danger ? 2 : percent >= warning ? 1 : 0 }
  var ink: NSColor {
    level < 0
      ? .secondaryLabelColor : level == 2 ? .systemRed : level == 1 ? .systemOrange : .systemMint
  }
  var turnHint: String {
    guard let n = activity.estimate, n <= 3 else { return "" }
    if n == 0 { return tr("已满", "Full") }
    return tr("≈\(n) 轮", n == 1 ? "≈1 turn" : "≈\(n) turns")
  }
  var helpers = [String]()
  var nextDiscovery = Date.distantPast
  var suggest: Bool { detect && level >= 0 && (near || level >= 1) && !helpers.isEmpty }
  func discover() {
    guard detect, !smoke, level >= 0, near || level >= 1, Date() >= nextDiscovery else { return }
    nextDiscovery = Date().addingTimeInterval(120)
    DispatchQueue.global(qos: .utility).async {
      let names = installedCompressionSkills()
      DispatchQueue.main.async {
        guard self.detect else { return }
        if self.helpers != names {
          self.helpers = names
          self.needsDisplay = true
          self.syncStatus()
        }
      }
    }
  }
  @objc func copySkill(_ item: NSMenuItem) {
    guard detect, let name = item.representedObject as? String, helpers.contains(name) else {
      return
    }
    let prompt =
      "$" + name + " "
      + tr(
        "请压缩当前对话，保留目标、重要决定、约束、文件位置和下一步。",
        "Compact this conversation, preserving goals, decisions, constraints, file locations and next steps."
      )
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(prompt, forType: .string)
  }
  var badge: String {
    guard level >= 0 else { return "–" }
    return "\(percent)%" + (turnHint.isEmpty ? "" : "  ·  " + turnHint) + (suggest ? " ✦" : "")
  }
  var iconKey = ""
  func progressIcon() -> NSImage {
    let value = min(100, max(percent, 0))
    let stage = level
    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
      let center = NSPoint(x: 9, y: 9)
      let base: NSColor = stage == 2 ? .systemRed : stage == 1 ? .systemOrange : .black
      func stroke(_ path: NSBezierPath, _ color: NSColor) {
        path.lineWidth = 2.1
        path.lineCapStyle = .round
        color.setStroke()
        path.stroke()
      }
      stroke(NSBezierPath(ovalIn: NSMakeRect(2, 2, 14, 14)), base.withAlphaComponent(0.23))
      if value > 0 {
        let arc = NSBezierPath()
        arc.appendArc(
          withCenter: center, radius: 7, startAngle: 90, endAngle: 90 - 3.6 * CGFloat(value),
          clockwise: true)
        stroke(arc, base)
      }
      return true
    }
    image.isTemplate = stage <= 0
    image.accessibilityDescription = tr("上下文占用", "Context usage")
    return image
  }
  var forecast: String {
    guard let n = activity.estimate else { return tr("轮数样本不足", "More turns needed") }
    if n == 0 { return tr("已达窗口上限", "Context limit reached") }
    return n > 99
      ? tr("预计超过 99 轮", "Over 99 turns left")
      : tr("预计约 \(n) 轮到上限", n == 1 ? "About 1 turn left" : "About \(n) turns left")
  }
  func syncStatus() {
    if prefs.bool(forKey: "menuOnly"), status == nil {
      let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
      status = item
      iconKey = ""
      item.button?.imagePosition = .imageLeading
      item.button?.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
      item.button?.target = self
      item.button?.action = #selector(showMenu)
    } else if !prefs.bool(forKey: "menuOnly"), let old = status {
      NSStatusBar.system.removeStatusItem(old)
      status = nil
    }
    guard let button = status?.button else { return }
    let key = "\(level):\(percent)"
    if iconKey != key {
      button.image = progressIcon()
      iconKey = key
    }
    let newTitle = badge
    if button.title != newTitle { button.title = newTitle }
    if button.toolTip != toolTip { button.toolTip = toolTip }
  }
  @objc func switchMode() {
    prefs.set(status == nil, forKey: "menuOnly")
    syncStatus()
    if status != nil { meterPanel.orderOut(nil) }
  }
  @objc func showMenu() {
    guard let b = status?.button else { return }
    let menu = makeMenu()
    menuOpen = true
    defer { menuOpen = false }
    menu.popUp(positioning: nil, at: NSPoint(x: 0, y: b.bounds.minY), in: b)
  }
  @objc func threshold(_ sender: NSMenuItem) {
    prefs.set(abs(sender.tag), forKey: sender.tag < 0 ? "warning" : "danger")
    size = -1
    if !smoke { update() }
  }
  @objc func language(_ sender: NSMenuItem) {
    prefs.set(sender.representedObject as? String, forKey: "uiLanguage")
    nextLoad = .distantPast
    size = -1
    label = ""
    if !smoke { update() }
  }
  func details(_ menu: NSMenu) {

    let title = menu.addItem(withTitle: shortName(label), action: nil, keyEquivalent: "")
    title.toolTip = label
    menu.addItem(withTitle: pct < 0 ? note : forecast, action: nil, keyEquivalent: "")
    if suggest {
      let actions = NSMenu()
      menu.addItem(
        withTitle: tr("✦ 提前压缩 · 复制指令", "✦ Compact early · Copy prompt"), action: nil,
        keyEquivalent: ""
      ).submenu = actions
      for name in helpers {
        let item = actions.addItem(
          withTitle: shortName("$" + name), action: #selector(copySkill(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = name
        item.toolTip = tr(
          "复制后，粘贴到目标对话并确认发送。", "Paste in the intended chat and review before sending.")
      }
    }
    let history = NSMenu()
    menu.addItem(
      withTitle: tr(
        "压缩记录 · \(activity.compactions.count) 次", "Compactions · \(activity.compactions.count)"),
      action: nil, keyEquivalent: ""
    ).submenu = history
    if activity.compactions.isEmpty {
      history.addItem(
        withTitle: tr("未检测到压缩记录", "No compactions recorded"), action: nil, keyEquivalent: "")
    }
    for date in activity.compactions.reversed() {
      history.addItem(
        withTitle: date.formatted(date: .numeric, time: .standard), action: nil, keyEquivalent: "")
    }
    privacyMenu(menu)
    if statsEnabled && !smoke {
      let stats = NSMenu()
      menu.addItem(
        withTitle: tr("用量统计 · 本地对话", "Usage · Local chats"), action: nil, keyEquivalent: ""
      ).submenu = stats
      func fill(_ data: [Date: Int]) {
        stats.removeAllItems()
        let (day, week) = totals(data, now: Date())
        for s in [
          tr("今日  \(day.formatted()) tokens", "Today  \(day.formatted()) tokens"),
          tr("本周  \(week.formatted()) tokens", "This week  \(week.formatted()) tokens"),
          tr("周一起 · 含缓存输入", "From Monday · Includes cached input"),
        ] {
          stats.addItem(withTitle: s, action: nil, keyEquivalent: "")
        }
      }
      if loaded {
        fill(days)
      } else {
        stats.addItem(withTitle: tr("正在统计…", "Calculating…"), action: nil, keyEquivalent: "")
      }
      if !scanning && (!loaded || Date() >= nextSummary) {
        scanning = true
        let worker = summaryReader ?? Reader(totalsOnly: true)
        summaryReader = worker
        worker.load(chats.map { $0.url }) { _, data in
          guard self.summaryReader === worker && self.statsEnabled else { return }
          self.scanning = false
          self.days = data
          self.loaded = true
          self.nextSummary = Date().addingTimeInterval(60)
          fill(data)
        }
      }
    }
    let settings = NSMenu()
    menu.addItem(
      withTitle: tr("预警阈值 · \(warning)% / \(danger)%", "Alerts · \(warning)% / \(danger)%"),
      action: nil, keyEquivalent: ""
    )
    .submenu = settings
    for low in [true, false] {
      let options = NSMenu()
      settings.addItem(
        withTitle: low ? tr("橙色 · 总结", "Orange · Summarize") : tr("红色 · 交接", "Red · Hand off"),
        action: nil, keyEquivalent: ""
      )
      .submenu = options
      for n in stride(from: 5, through: 100, by: 5) where low ? n < danger : n > warning {
        let opt = options.addItem(
          withTitle: "\(n)%", action: #selector(threshold(_:)), keyEquivalent: "")
        opt.tag = low ? -n : n
        opt.target = self
        opt.state = n == (low ? warning : danger) ? .on : .off
      }
    }
    menu.addItem(
      withTitle: status == nil ? tr("切换到菜单栏", "Use menu bar") : tr("恢复浮窗", "Show floating ring"),
      action: #selector(switchMode), keyEquivalent: ""
    ).target = self
    let langs = NSMenu()
    menu.addItem(withTitle: "语言 / Language", action: nil, keyEquivalent: "").submenu = langs
    for (code, name) in [("auto", tr("跟随系统", "System default")), ("zh", "简体中文"), ("en", "English")]
    {
      let item = langs.addItem(withTitle: name, action: #selector(language(_:)), keyEquivalent: "")
      item.target = self
      item.representedObject = code
      item.state = (prefs.string(forKey: "uiLanguage") ?? "auto") == code ? .on : .off
    }
    menu.addItem(.separator())
  }
  var pin: String?
  var nextLoad = Date.distantPast
  var lastID = ""
  func update() {
    defer {
      discover()
      syncStatus()
    }
    if pin == nil { poll() }
    let id = pin ?? route
    if !id.isEmpty && (lastID != id || Date() >= nextLoad) {
      catalog()
      lastID = id
      nextLoad = Date().addingTimeInterval(chats.contains(where: { $0.id == id }) ? 30 : 4)
    }
    guard let c = chats.first(where: { $0.id == id }) else {
      if label == tr("等待本地对话", "Waiting for a local chat") && size == -1 { return }
      activity = Activity()
      pct = -1
      label = tr("等待本地对话", "Waiting for a local chat")
      note = tr("右键选择对话", "Right-click to select a chat")
      size = -1
      toolTip = nil
      needsDisplay = true
      return
    }
    if file != c.url || label != c.name {
      activity = Activity()
      file = c.url
      label = c.name
      size = -1
    }
    let s = byteCount(file) ?? -2
    if size == s { return }
    size = s
    let target = file
    if s < 0 {
      activity = Activity()
      pct = -1
      note = tr("无法读取", "Cannot read log")
      toolTip = nil
      needsDisplay = true
      return
    }
    if !activity.fresh {
      pct = -1
      note = tr("正在读取…", "Reading…")
      toolTip = nil
      needsDisplay = true
    }
    reader.load([target]) { a, _ in
      guard target == file, self.size == s else { return }
      self.activity = a
      if a.fresh {
        self.pct = Double(a.used) / Double(a.capacity)
        let msg =
          self.near
          ? tr(
            "约 \(a.estimate ?? 0) 轮", a.estimate == 1 ? "~1 turn" : "~\(a.estimate ?? 0) turns")
          : self.level == 2
            ? tr("请交接", "Hand off") : self.level == 1 ? tr("先总结", "Recap") : tr("充足", "OK")
        self.note = String(
          format: tr("余 %.1fk · %@", "%.1fk left · %@"), Double(max(0, a.capacity - a.used)) / 1000,
          msg)
        self.toolTip =
          tr(
            "\(self.label)\n\(a.used) / \(a.capacity) tokens\n\(self.forecast) · 压缩 \(a.compactions.count) 次",
            "\(self.label)\n\(a.used) / \(a.capacity) tokens\n\(self.forecast) · Compactions: \(a.compactions.count)"
          )
      } else {
        self.pct = -1
        self.note = tr("等待用量记录", "Waiting for token data")
        self.toolTip = nil
      }
      self.needsDisplay = true
      self.discover()
      self.syncStatus()
    }
  }
  override func draw(_ dirtyRect: NSRect) {
    // Draw directly into the transparent panel so the window shadow follows
    // the same alpha silhouette as the visible background in both appearances.
    dirtyRect.fill(using: .clear)
    let shape = NSBezierPath(
      roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 16.5, yRadius: 16.5)
    NSColor.windowBackgroundColor.withAlphaComponent(0.96).setFill()
    shape.fill()
    NSColor.separatorColor.withAlphaComponent(0.20).setStroke()
    shape.stroke()
    shape.addClip()
    func arc(_ v: Double, _ color: NSColor) {
      let path = NSBezierPath()
      path.appendArc(
        withCenter: NSPoint(x: 29, y: 28), radius: 20, startAngle: 90, endAngle: 90 - 360 * v,
        clockwise: true)
      path.lineWidth = 2.8
      path.lineCapStyle = .round
      color.setStroke()
      path.stroke()
    }
    arc(1, NSColor.labelColor.withAlphaComponent(0.13))
    if pct > 0 { arc(min(1, pct), ink) }
    func title(_ str: String, _ x: CGFloat, _ y: CGFloat, _ font: CGFloat, _ color: NSColor) {
      let a: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: font, weight: .semibold), .foregroundColor: color,
      ]
      str.draw(
        at: NSPoint(x: x == 0 ? 29 - str.size(withAttributes: a).width / 2 : x, y: y),
        withAttributes: a)
    }
    let split = mini && !turnHint.isEmpty && pct >= 0
    title(pct < 0 ? "–" : "\(percent)%", 0, split ? 26 : 21, 11, .labelColor)
    if split { title(turnHint, 0, 17, 7.5, .secondaryLabelColor) }
    if suggest { title("✦", mini ? 44 : 211, mini ? 36 : 30, 11, .labelColor) }
    if mini { return }
    let style = NSMutableParagraphStyle()
    style.lineBreakMode = .byTruncatingTail
    label.draw(
      in: NSMakeRect(60, 26, suggest ? 146 : 161, 20),
      withAttributes: [
        .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
        .foregroundColor: NSColor.labelColor,
        .paragraphStyle: style,
      ])
    title(
      (pct < 0 ? "" : pin == nil ? tr("跟随 · ", "Auto · ") : tr("固定 · ", "Pin · ")) + note, 60, 11,
      tr("zh", "en") == "en" ? 10 : 11, .secondaryLabelColor)
  }
  override func rightMouseDown(with event: NSEvent) {
    menuOpen = true
    defer { menuOpen = false }
    NSMenu.popUpContextMenu(makeMenu(), with: event, for: self)
  }
  func makeMenu() -> NSMenu {
    if !smoke { catalog() }
    let menu = NSMenu()
    details(menu)
    let auto = menu.addItem(
      withTitle: tr("自动跟随当前对话", "Follow active chat"), action: #selector(selectLog(_:)),
      keyEquivalent: "")
    auto.target = self
    auto.state = pin == nil ? .on : .off
    menu.addItem(.separator())

    menu.addItem(withTitle: tr("固定查看 · 最近活动", "Pin a recent chat"), action: nil, keyEquivalent: "")
    var group = menu
    var counts = [String: Int]()
    for (i, c) in chats.enumerated() {
      if i == 8 || (i > 8 && (i - 8) % 12 == 0) {
        let start = i + 1
        let end = min(i + 12, chats.count)
        let entry = menu.addItem(
          withTitle: tr("更多对话  \(start)–\(end)", "More chats  \(start)–\(end)"), action: nil,
          keyEquivalent: "")
        group = NSMenu()
        entry.submenu = group
      }
      let stamp = String(c.url.lastPathComponent.dropFirst(8).prefix(16)).replacingOccurrences(
        of: "T", with: " ")
      let name = shortName(c.name)
      counts[name, default: 0] += 1
      let n = counts[name]!
      let item = group.addItem(
        withTitle: n == 1 ? name : name + " (\(n))", action: #selector(selectLog(_:)),
        keyEquivalent: "")
      item.target = self
      item.representedObject = c.id
      item.state = c.id == (pin ?? route) ? .on : .off
      item.toolTip = masked ? nil : c.name + "\n" + stamp
    }
    menu.addItem(.separator())
    menu.addItem(
      withTitle: mini ? tr("展开标题与余量", "Show details") : tr("仅显示圆环", "Ring only"),
      action: #selector(toggleMini), keyEquivalent: ""
    ).target = self
    menu.addItem(
      withTitle: tr("恢复右侧默认位置", "Reset position"), action: #selector(resetPosition),
      keyEquivalent: ""
    )
    .target = self
    menu.addItem(.separator())
    menu.addItem(
      withTitle: tr("退出上下文环", "Quit ContextRing"), action: #selector(NSApplication.terminate(_:)),
      keyEquivalent: "")
    return menu
  }
  @objc func selectLog(_ item: NSMenuItem) {
    pin = item.representedObject as? String
    size = -1
    update()
  }
}
let ring = Ring(frame: meterPanel.contentView!.bounds)
meterPanel.contentView = ring
meterPanel.hasShadow = true
meterPanel.isOpaque = false
meterPanel.backgroundColor = .clear
meterPanel.level = .floating
meterPanel.hidesOnDeactivate = false
meterPanel.isMovableByWindowBackground = false
meterPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
if smoke {
  prefs.removePersistentDomain(forName: "ContextRing.Smoke")
  for appearance in [NSAppearance.Name.aqua, .darkAqua] {
    for compact in [true, false] {
      let testRing = Ring(frame: NSMakeRect(0, 0, compact ? 58 : 232, 56))
      testRing.appearance = NSAppearance(named: appearance)
      testRing.mini = compact
      testRing.pct = 0.55
      let bitmap = testRing.bitmapImageRepForCachingDisplay(in: testRing.bounds)!
      testRing.cacheDisplay(in: testRing.bounds, to: bitmap)
      for x in [1, bitmap.pixelsWide - 2] {
        for y in [1, bitmap.pixelsHigh - 2] {
          precondition(bitmap.colorAt(x: x, y: y)!.alphaComponent == 0)
        }
      }
      precondition(
        bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2)!.alphaComponent > 0.9)
    }
  }
  print("transparent corners OK")
  let menu = ring.makeMenu()
  precondition(menu.items.contains { $0.title == tr("切换到菜单栏", "Use menu bar") })
  let langs = menu.item(withTitle: "语言 / Language")!.submenu!
  for (index, expected) in [(2, "Use menu bar"), (1, "切换到菜单栏")] {
    ring.language(langs.items[index])
    precondition(ring.makeMenu().item(withTitle: expected) != nil)
  }
  print("language OK")
  ring.activity.capacity = 100
  ring.activity.used = 55
  ring.activity.fresh = true
  ring.activity.growth = [15, 15]
  ring.pct = 0.55
  precondition(
    ring.near && ring.activity.estimate == 3 && ring.ink == NSColor.systemMint
      && ring.badge == "55%  ·  ≈3 轮" && ring.progressIcon().isTemplate)
  precondition(compressionName("---\nname: context-compact\n---") == "context-compact")
  precondition(compressionName("---\nname: file-compress\n---") == nil)
  precondition(compressionName("---\nname: context-compact;bad\n---") == nil)
  precondition(!masked && !ring.statsEnabled && !ring.detect)
  chats = [Chat(id: UUID().uuidString, name: "示例标题", url: root)]
  let normal = ring.makeMenu()
  precondition(normal.item(withTitle: "示例标题")?.toolTip?.hasPrefix("示例标题") == true)
  let privacy = normal.item(withTitle: "隐私与数据")!.submenu!
  ring.option(privacy.items[0])
  precondition(masked && chats.isEmpty && ring.toolTip == nil)
  let privateID = UUID().uuidString
  let safeName = alias(privateID)
  chats = [Chat(id: privateID, name: safeName, url: root)]
  let maskedMenu = ring.makeMenu()
  precondition(
    maskedMenu.item(withTitle: safeName)?.toolTip == nil
      && maskedMenu.item(withTitle: safeName) != nil)
  precondition(maskedMenu.item(withTitle: "用量统计 · 本地对话") == nil)
  ring.option(privacy.items[0])
  precondition(!masked)
  ring.option(privacy.items[2])
  precondition(ring.statsEnabled)
  ring.option(privacy.items[2])
  precondition(!ring.statsEnabled && ring.days.isEmpty)
  ring.option(privacy.items[1])
  ring.helpers = ["context-compact"]
  precondition(
    ring.suggest && ring.badge.hasSuffix("✦")
      && ring.makeMenu().item(withTitle: "✦ 提前压缩 · 复制指令") != nil)
  ring.activity.growth = []
  precondition(!ring.suggest)
  ring.option(privacy.items[1])
  precondition(!ring.detect && ring.helpers.isEmpty)
  print("privacy options and skill hints OK")
  for (fraction, level) in [(0.7499, 0), (0.75, 1), (0.8999, 1), (0.9, 2)] {
    ring.pct = fraction
    precondition(ring.level == level && ring.progressIcon().isTemplate == (level == 0))
  }
  ring.activity.growth = [1, 1]
  ring.pct = 0.80
  precondition(!ring.near && ring.level == 1 && ring.badge == "80%")
  print("55% and thresholds OK")
  let opt = NSMenuItem()
  opt.tag = -65
  ring.threshold(opt)
  precondition(ring.warning == 65 && ring.danger == 90)
  ring.pct = 0.7
  precondition(ring.ink == NSColor.systemOrange)
  ring.switchMode()
  precondition(ring.status?.button != nil)
  ring.switchMode()
  precondition(ring.status == nil)
  prefs.removePersistentDomain(forName: "ContextRing.Smoke")
  print("menu OK")
  exit(0)
}
var nextBounds = Date.distantPast
func refresh() {
  if ring.anchor != nil || ring.menuOpen { return }
  if prefs.bool(forKey: "menuOnly") {
    ring.update()
    return
  }
  if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.openai.codex" {
    if Date() >= nextBounds || !meterPanel.isVisible {
      let box = hostBounds()
      if box != ring.box { ring.place(box) }
      nextBounds = Date().addingTimeInterval(NSEvent.pressedMouseButtons != 0 ? 0.5 : 2.5)
    }
    ring.update()
    if !meterPanel.isVisible { meterPanel.orderFrontRegardless() }
  } else if meterPanel.isVisible {
    meterPanel.orderOut(nil)
  }
}
refresh()
let timer = Timer.scheduledTimer(withTimeInterval: 0.65, repeats: true) { _ in
  autoreleasepool { refresh() }
}
timer.tolerance = 0.12
app.run()
