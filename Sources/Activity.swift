import Foundation

struct Activity {
  var aggregate = true
  var offset: UInt64 = 0
  var lastTotal = 0, used = 0, capacity = 0
  var previous: Int?
  var growth = [Int]()
  var compactions = [Date]()
  var days = [Date: Int]()
  var fresh = false
  var sampled = false
  var estimate: Int? {
    guard growth.count >= 2, capacity > 0, fresh else { return nil }
    let mean = Double(growth.reduce(0, +)) / Double(growth.count)
    guard mean > 0 else { return nil }
    return Int(ceil(Double(max(0, capacity - used)) / mean))
  }
  mutating func consume(_ data: Data, clock: ISO8601DateFormatter) {
    let head = String(decoding: data.prefix(145), as: UTF8.self)
    guard
      let stamp = head.components(separatedBy: "\"timestamp\":\"").dropFirst().first?.prefix(
        while: { $0 != "\"" }),
      let date = clock.date(from: String(stamp)) ?? ISO8601DateFormatter().date(from: String(stamp))
    else { return }
    if head.contains("\"type\":\"compacted\"") {
      compactions.append(date)
      previous = nil
      growth = []
      fresh = false
      sampled = false
      return
    }
    if head.contains("\"type\":\"task_complete\"") && sampled {
      if let p = previous, used > p { growth = Array((growth + [used - p]).suffix(5)) }
      previous = used
      sampled = false
      return
    }
    guard head.contains("\"type\":\"token_count\""),
      let o = try? JSONSerialization.jsonObject(with: data) as? Dict,
      let payload = o["payload"] as? Dict, let info = payload["info"] as? Dict
    else { return }
    if aggregate, let total = (info["total_token_usage"] as? Dict)?["total_tokens"] as? Int,
      total >= 0
    {
      let delta = total >= lastTotal ? total - lastTotal : total
      days[Calendar.current.startOfDay(for: date), default: 0] += delta
      lastTotal = total
    }
    guard let cap = info["model_context_window"] as? Int, cap > 0,
      let n = (info["last_token_usage"] as? Dict)?["total_tokens"] as? Int, n >= 0
    else { return }
    if capacity != cap {
      previous = nil
      growth = []
    }
    capacity = cap
    used = n
    fresh = true
    sampled = true
  }
  mutating func read(_ url: URL, clock: ISO8601DateFormatter, stop: () -> Bool = { false }) {
    guard let f = localInput(url) else { return }
    defer { try? f.close() }
    guard let end = try? f.seekToEnd() else { return }
    if end < offset { self = Activity(aggregate: aggregate) }
    guard end > offset else { return }
    try? f.seek(toOffset: offset)
    var cursor = offset
    var line = Data()
    while cursor < end {
      if stop() { return }
      let block = f.readData(ofLength: Int(min(262144, end - cursor)))
      if block.isEmpty { break }
      var i = block.startIndex
      while i < block.endIndex {
        let j = block[i...].firstIndex(of: 10) ?? block.endIndex
        line.append(block[i..<j].prefix(max(0, 32768 - line.count)))
        if j < block.endIndex {
          let h = line.prefix(150)
          if h.range(of: Data("\"token_count\"".utf8)) != nil
            || h.range(of: Data("\"task_complete\"".utf8)) != nil
            || h.range(of: Data("\"compacted\"".utf8)) != nil
          {
            autoreleasepool { consume(line, clock: clock) }
          }
          offset = cursor + UInt64(j + 1)
          line.removeAll(keepingCapacity: true)
        }
        i = j + 1
      }
      cursor += UInt64(block.count)
    }
  }
}
func totals(_ days: [Date: Int], now: Date) -> (Int, Int) {
  var cal = Calendar.current
  cal.firstWeekday = 2
  let today = cal.startOfDay(for: now)
  let monday = cal.dateInterval(of: .weekOfYear, for: today)!.start
  return (days[today] ?? 0, days.filter { $0.key >= monday && $0.key <= today }.values.reduce(0, +))
}
final class Reader {
  private let totalsOnly: Bool
  private let cancelled = Progress(totalUnitCount: 1)
  init(totalsOnly: Bool = false) { self.totalsOnly = totalsOnly }
  func cancel() { cancelled.cancel() }
  private let queue = DispatchQueue(label: "ContextRing.reader", qos: .utility)
  private var cache = [URL: Activity]()
  private let clock: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f
  }()
  func load(_ urls: [URL], done: @escaping (Activity, [Date: Int]) -> Void) {
    queue.async {
      var days = [Date: Int]()
      if !self.totalsOnly, let url = urls.first { self.cache = self.cache.filter { $0.key == url } }
      for url in urls {
        if self.cancelled.isCancelled { return }
        var a = self.cache[url] ?? Activity(aggregate: self.totalsOnly)
        a.read(url, clock: self.clock, stop: { self.cancelled.isCancelled })
        self.cache[url] = a
        for (day, n) in a.days { days[day, default: 0] += n }
      }
      let first = urls.first.flatMap { self.cache[$0] } ?? Activity()
      let result = days
      DispatchQueue.main.async { done(first, result) }
    }
  }
}
func testActivity() {
  let f = ISO8601DateFormatter()
  f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
  let d = Date()
  let t = f.string(from: d)
  var a = Activity()
  func send(_ type: String, _ n: Int = 0) {
    let s =
      #"{"timestamp":"\#(t)","type":"event_msg","payload":{"type":"\#(type)","info":{"model_context_window":100,"last_token_usage":{"total_tokens":\#(n)},"total_token_usage":{"total_tokens":\#(n)}}}}"#
    a.consume(Data(s.utf8), clock: f)
  }
  for n in [20, 40, 60] {
    send("token_count", n)
    send("task_complete")
  }
  send("token_count", 60)
  precondition(a.estimate == 2 && totals(a.days, now: d).0 == 60)
  send("compacted")
  precondition(a.estimate == nil && a.compactions.count == 1)
  send("token_count", 10)
  precondition(totals(a.days, now: d).1 == 70)
  print("activity OK")
}

func testReader() throws {
  let tmp = testTemp.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: tmp) }
  let clock = ISO8601DateFormatter()
  clock.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
  var a = Activity()
  let record =
    #"{"timestamp":"2026-12-26T09:12:00.123Z","type":"event_msg","payload":{"type":"token_count","info":{"last_token_usage":{"total_tokens":42},"model_context_window":100}}}"#
  var data = Data(("invalid\n" + record).utf8)
  try data.write(to: tmp)
  a.read(tmp, clock: clock)
  precondition(!a.fresh)
  data.append(10)
  try data.write(to: tmp)
  a.read(tmp, clock: clock)
  precondition(a.used == 42 && a.capacity == 100)
  let cal = Calendar.current
  let monday = cal.date(from: DateComponents(year: 2026, month: 12, day: 21))!
  let sunday = cal.date(byAdding: .day, value: -1, to: monday)!
  let t = totals([monday: 10, sunday: 50], now: monday)
  precondition(t.0 == 10 && t.1 == 10)
  print("incremental read and week boundary OK")
}
