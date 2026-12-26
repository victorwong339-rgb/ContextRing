import Foundation

// Read only the metadata header of directly installed skills. Never execute or
// copy arbitrary instructions out of a manifest.
func compressionName(_ text: String) -> String? {
  let lines = text.components(separatedBy: .newlines)
  guard lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") else { return nil }
  let header = lines[1..<end]
  guard let field = header.first(where: { $0.hasPrefix("name:") }) else { return nil }
  let name = field.dropFirst(5).trimmingCharacters(in: CharacterSet(charactersIn: " \t'\""))
  guard name.range(of: "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,63}$", options: .regularExpression) != nil
  else { return nil }
  let words = (name + " " + (header.first(where: { $0.hasPrefix("description:") }) ?? ""))
    .lowercased().replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
  let matches = [
    "context compact", "compact context", "context compress", "compress context",
    "compact conversation", "conversation compact", "上下文压缩", "压缩上下文", "压缩对话", "对话压缩",
  ]
  return matches.contains(where: { words.contains($0) }) ? name : nil
}
func installedCompressionSkills() -> [String] {
  var found = Set<String>()
  for path in [".agents/skills", ".codex/skills"] {
    let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(path)
    let entries =
      (try? FileManager.default.contentsOfDirectory(
        at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
    for dir in entries {
      let url = dir.appendingPathComponent("SKILL.md")
      guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
        let f = try? FileHandle(forReadingFrom: url)
      else { continue }
      defer { try? f.close() }
      if let data = try? f.read(upToCount: 4096),
        let name = compressionName(String(decoding: data, as: UTF8.self))
      {
        found.insert(name)
      }
    }
  }
  return found.sorted()
}
