import Cocoa
import SQLite3

typealias Dict = [String: Any]
let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions")
let home = FileManager.default.homeDirectoryForCurrentUser
let logs = home.appendingPathComponent("Library/Logs/com.openai.codex")
let fm = FileManager.default
func latest(_ dir: URL, _ depth: Int) -> [URL] {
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
func poll() {
  // Discover rotated files periodically, then read only newly appended bytes.
  if Date() >= scanAfter {
    candidates = latest(logs, 3)
    scanAfter = Date().addingTimeInterval(6)
    offsets = offsets.filter { candidates.contains($0.key) }
    buffers = buffers.filter { candidates.contains($0.key) }
  }
  for u in candidates {
    if let bytes = try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize,
      UInt64(bytes) == offsets[u]
    {
      continue
    }
    var offset = offsets[u] ?? 0
    var pending = buffers[u] ?? Data()
    guard let f = try? FileHandle(forReadingFrom: u) else { continue }
    defer { try? f.close() }
    let end = (try? f.seekToEnd()) ?? 0
    if end < offset {
      offset = 0
      pending = Data()
    }
    guard end > offset else { continue }
    try? f.seek(toOffset: offset)
    let block = f.readData(ofLength: 1_048_576)
    offset += UInt64(block.count)
    pending.append(block)
    let lines = pending.split(separator: 10, omittingEmptySubsequences: false)
    pending = Data((lines.last ?? Data()).suffix(32768))
    offsets[u] = offset
    buffers[u] = pending
    for line in lines.dropLast()
    where line.prefix(180).range(of: Data("received browser sidebar owner sync ".utf8)) != nil {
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
func catalog() {
  var db: OpaquePointer?
  var stmt: OpaquePointer?
  defer {
    sqlite3_finalize(stmt)
    sqlite3_close(db)
  }
  guard
    sqlite3_open_v2(home.path + "/.codex/state_5.sqlite", &db, SQLITE_OPEN_READONLY, nil)
      == SQLITE_OK,
    sqlite3_prepare_v2(
      db,
      "SELECT id,rollout_path,substr(title,1,60) FROM threads WHERE archived=0 AND source='vscode' ORDER BY updated_at DESC",
      -1, &stmt, nil) == SQLITE_OK
  else { return }
  var names = [String: String]()
  if let data = try? Data(contentsOf: home.appendingPathComponent(".codex/session_index.jsonl")) {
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
    guard url.path.hasPrefix(root.path + "/"), url.pathExtension == "jsonl" else { continue }
    let title = (names[id] ?? field(2)).components(separatedBy: .newlines).joined(separator: " ")
    result.append(Chat(id: id, name: title.isEmpty ? "未命名对话" : title, url: url))
  }
  chats = result
}
var file = root.appendingPathComponent("unknown")
func usage(_ url: URL) -> (Int, Int)? {
  guard let f = try? FileHandle(forReadingFrom: url) else { return nil }
  defer { try? f.close() }
  var pos = (try? f.seekToEnd()) ?? 0
  var rest = Data()
  while pos > 0 {
    let n = min(pos, 65536)
    pos -= n
    try? f.seek(toOffset: pos)
    var data = f.readData(ofLength: Int(n))
    data.append(rest)
    let lines = data.split(separator: 10, omittingEmptySubsequences: false)
    for line in lines.dropFirst(pos > 0 ? 1 : 0).reversed()
    where line.prefix(220).range(of: Data("\"token_count\"".utf8)) != nil {
      if let obj = try? JSONSerialization.jsonObject(with: line) as? Dict,
        let p = obj["payload"] as? Dict, p["type"] as? String == "token_count",
        let info = p["info"] as? Dict, let cap = info["model_context_window"] as? Int, cap > 0,
        let last = info["last_token_usage"] as? Dict, let used = last["total_tokens"] as? Int
      {
        return (used, cap)
      }
    }
    rest = Data((lines.first ?? Data()).prefix(16384))
  }
  return nil
}
let prefs = UserDefaults.standard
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
  let tmp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try Data(
    #"{"payload":{"type":"token_count","info":{"last_token_usage":{"total_tokens":42},"model_context_window":100}}}"#
      .utf8
  ).write(to: tmp)

  let sample = usage(tmp)
  precondition(sample?.0 == 42 && sample?.1 == 100)
  try Data("invalid".utf8).write(to: tmp)
  precondition(usage(tmp) == nil)
  print("parser OK")
  try fm.removeItem(at: tmp)
  exit(0)
}
let app = NSApplication.shared
if let id = Bundle.main.bundleIdentifier,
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
  var note = "等待记录"
  var label = "上下文"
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
    if meterPanel.frame != target { meterPanel.setFrame(target, display: true) }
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

  var pin: String?
  var nextLoad = Date.distantPast
  var lastID = ""
  func update() {
    poll()
    let id = pin ?? route
    if !id.isEmpty && (lastID != id || Date() >= nextLoad) {
      catalog()
      lastID = id
      nextLoad = Date().addingTimeInterval(chats.contains(where: { $0.id == id }) ? 30 : 4)
    }
    guard let c = chats.first(where: { $0.id == id }) else {
      if label == "等待本地对话" && size == -1 { return }
      pct = -1
      label = "等待本地对话"
      note = "右键按标题选择"
      size = -1
      toolTip = nil
      needsDisplay = true
      return
    }
    if file != c.url || label != c.name {
      file = c.url
      label = c.name
      size = -1
    }
    let s = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -2
    if size == s { return }
    size = s
    if let (u, c) = usage(file) {
      pct = Double(u) / Double(c)
      note = String(
        format: "余 %.1fk · %@", Double(max(0, c - u)) / 1000,
        pct >= 0.9 ? "请交接" : pct >= 0.75 ? "先总结" : "充足")
      toolTip = "最近记录  \(u) / \(c) tokens\n\(label)\n单击收起或展开 · 拖动定位 · 右键切换"
    } else {
      pct = -1
      note = "等待用量记录"
      toolTip = nil
    }
    needsDisplay = true
  }
  override func draw(_ dirtyRect: NSRect) {
    let ink: NSColor = pct >= 0.9 ? .systemRed : pct >= 0.75 ? .systemOrange : .systemMint
    NSColor(white: 0.10, alpha: 0.96).setFill()
    NSBezierPath(roundedRect: bounds, xRadius: 17, yRadius: 17).fill()
    func arc(_ v: Double, _ color: NSColor) {
      let path = NSBezierPath()
      path.appendArc(
        withCenter: NSPoint(x: 29, y: 28), radius: 20, startAngle: 90, endAngle: 90 - 360 * v,
        clockwise: true)
      path.lineWidth = 3.5
      path.lineCapStyle = .round
      color.setStroke()
      path.stroke()
    }
    arc(1, .darkGray)
    if pct > 0 { arc(min(1, pct), ink) }
    func title(_ str: String, _ x: CGFloat, _ y: CGFloat, _ font: CGFloat, _ color: NSColor) {
      let a: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: font, weight: .semibold), .foregroundColor: color,
      ]
      str.draw(
        at: NSPoint(x: x == 0 ? 29 - str.size(withAttributes: a).width / 2 : x, y: y),
        withAttributes: a)
    }
    title(pct < 0 ? "–" : "\(Int(pct*100))%", 0, 21, 11, .white)
    if mini { return }
    let style = NSMutableParagraphStyle()
    style.lineBreakMode = .byTruncatingTail
    label.draw(
      in: NSMakeRect(60, 26, 161, 20),
      withAttributes: [
        .font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.white,
        .paragraphStyle: style,
      ])
    title((pct < 0 ? "" : pin == nil ? "跟随 · " : "固定 · ") + note, 60, 11, 11, ink)
  }
  override func rightMouseDown(with event: NSEvent) {
    catalog()
    let menu = NSMenu()
    let auto = menu.addItem(
      withTitle: "自动跟随当前对话", action: #selector(selectLog(_:)), keyEquivalent: "")
    auto.target = self
    auto.state = pin == nil ? .on : .off
    menu.addItem(.separator())
    menuOpen = true
    defer { menuOpen = false }
    menu.addItem(withTitle: "固定查看 · 最近活动", action: nil, keyEquivalent: "")
    var group = menu
    var counts = [String: Int]()
    for (i, c) in chats.enumerated() {
      if i == 8 || (i > 8 && (i - 8) % 12 == 0) {
        let start = i + 1
        let end = min(i + 12, chats.count)
        let entry = menu.addItem(withTitle: "更多对话  \(start)–\(end)", action: nil, keyEquivalent: "")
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
      item.toolTip = c.name + "\n" + stamp
    }
    menu.addItem(.separator())
    menu.addItem(
      withTitle: mini ? "展开标题与余量" : "仅显示圆环", action: #selector(toggleMini), keyEquivalent: ""
    ).target = self
    menu.addItem(withTitle: "恢复右侧默认位置", action: #selector(resetPosition), keyEquivalent: "")
      .target = self
    menu.addItem(.separator())
    menu.addItem(
      withTitle: "退出上下文环", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
    NSMenu.popUpContextMenu(menu, with: event, for: self)
  }
  @objc func selectLog(_ item: NSMenuItem) {
    pin = item.representedObject as? String
    size = -1
    update()
  }
}
let ring = Ring(frame: meterPanel.contentView!.bounds)
meterPanel.contentView = ring
meterPanel.isOpaque = false
meterPanel.backgroundColor = .clear
meterPanel.level = .floating
meterPanel.hidesOnDeactivate = false
meterPanel.isMovableByWindowBackground = false
meterPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
var nextBounds = Date.distantPast
func refresh() {
  if ring.anchor != nil || ring.menuOpen { return }
  if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.openai.codex" {
    if Date() >= nextBounds || !meterPanel.isVisible {
      let box = hostBounds()
      if box != ring.box { ring.place(box) }
      nextBounds = Date().addingTimeInterval(1.2)
    }
    ring.update()
    if !meterPanel.isVisible { meterPanel.orderFrontRegardless() }
  } else if meterPanel.isVisible {
    meterPanel.orderOut(nil)
  }
}
refresh()
let timer = Timer.scheduledTimer(withTimeInterval: 0.65, repeats: true) { _ in refresh() }
timer.tolerance = 0.12
app.run()
