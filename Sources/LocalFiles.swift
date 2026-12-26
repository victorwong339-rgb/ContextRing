import Darwin
import Foundation

// Refuse symlinks at any path component, including on a later reopen.
func localInput(_ url: URL, directory: Bool = false) -> FileHandle? {
  let fd = open(
    url.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK | (directory ? O_DIRECTORY : 0))
  guard fd >= 0 else { return nil }
  var info = stat()
  guard fstat(fd, &info) == 0, info.st_uid == getuid(),
    (info.st_mode & S_IFMT) == (directory ? S_IFDIR : S_IFREG),
    directory || info.st_nlink == 1
  else {
    close(fd)
    return nil
  }
  return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
}
func validSession(_ url: URL, id: String, base: URL) -> Bool {
  guard UUID(uuidString: id) != nil, url.path.hasPrefix(base.path + "/"),
    url.standardizedFileURL.path == url.path
  else { return false }
  let parts = url.path.dropFirst(base.path.count + 1).split(separator: "/")
  guard parts.count == 4, parts.last?.hasPrefix("rollout-") == true,
    parts.last?.hasSuffix("-" + id + ".jsonl") == true
  else { return false }
  return zip(parts, [4, 2, 2]).allSatisfy { part, n in
    part.count == n && part.allSatisfy { $0.isASCII && $0.isNumber }
  }
}
func checkLocalFiles() throws {
  let dir = testTemp.appendingPathComponent(
    UUID().uuidString)
  let manager = FileManager.default
  try manager.createDirectory(at: dir, withIntermediateDirectories: false)
  defer { try? manager.removeItem(at: dir) }
  let file = dir.appendingPathComponent("sample")
  try Data("test".utf8).write(to: file)
  precondition(localInput(file) != nil)
  let link = dir.appendingPathComponent("link")
  try manager.createSymbolicLink(at: link, withDestinationURL: dir)
  precondition(localInput(link.appendingPathComponent("sample")) == nil)
  let id = UUID().uuidString
  let path = "2026/01/01/rollout-test-" + id + ".jsonl"
  precondition(validSession(dir.appendingPathComponent(path), id: id, base: dir))
  precondition(!validSession(dir.appendingPathComponent("../" + path), id: id, base: dir))
  precondition(!validSession(dir.appendingPathComponent(path), id: UUID().uuidString, base: dir))
  print("path checks OK")
}
var testTemp: URL {
  let temp = FileManager.default.temporaryDirectory
  guard let resolved = realpath(temp.path, nil) else { return temp }
  defer { free(resolved) }
  return URL(fileURLWithPath: String(cString: resolved))
}
