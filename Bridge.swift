import CoreFoundation
// Optional Chrome Native Messaging host. State exists only for the active extension session.
import Foundation

private let key = "local.buds6proformac.youtube" as CFString
private let mutex = NSLock()
private var latest = Data()
private func route(
  _: CFMessagePort?, _ command: Int32, _ payload: CFData?, _ context: UnsafeMutableRawPointer?
) -> Unmanaged<CFData>? {
  mutex.lock()
  let current = latest
  mutex.unlock()
  var output: [String: Any]?
  if (2...4).contains(command) {
    output = ["action": ["Prev", "PlPs", "Next"][Int(command - 2)]]
  } else if command == 5 {
    guard let payload, CFDataGetLength(payload) <= 256,
      let request = try? JSONSerialization.jsonObject(with: payload as Data) as? [String: Any],
      let id = request["id"] as? String, let seconds = request["seconds"] as? Double,
      let song = try? JSONSerialization.jsonObject(with: current) as? [String: Any],
      song["id"] as? String == id, let duration = song["duration"] as? Double,
      seconds.isFinite, seconds >= 0, seconds < duration
    else { return Unmanaged.passRetained(Data([0]) as CFData) }
    output = ["action": "Seek", "id": id, "seconds": seconds]
  }
  if let output, let bytes = try? JSONSerialization.data(withJSONObject: output) {
    var n = UInt32(bytes.count).littleEndian
    var message = Data(bytes: &n, count: 4)
    message.append(bytes)
    FileHandle.standardOutput.write(message)
  }
  return Unmanaged.passRetained((command == 5 ? Data([1]) : current) as CFData)
}
private func readBytes(_ n: Int) -> Data? {
  var result = Data()
  while result.count < n {
    let chunk = FileHandle.standardInput.readData(ofLength: n - result.count)
    guard !chunk.isEmpty else { return nil }
    result.append(chunk)
  }
  return result
}
guard
  CommandLine.arguments.dropFirst().first == "chrome-extension://nckehhminbenmbadigkphpegadfcbphf/",
  let port = CFMessagePortCreateLocal(nil, key, route, nil, nil),
  let source = CFMessagePortCreateRunLoopSource(nil, port, 0)
else { exit(1) }
CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
DispatchQueue.global(qos: .utility).async {
  while let raw = readBytes(4) {
    let n = Int(raw.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }.littleEndian)
    guard (1...8192).contains(n), let data = readBytes(n) else { break }
    mutex.lock()
    latest = data
    mutex.unlock()
    DistributedNotificationCenter.default().postNotificationName(
      .init("local.buds6proformac.youtube.updated"), object: nil, userInfo: nil,
      deliverImmediately: true)
  }
  exit(0)
}
CFRunLoopRun()
