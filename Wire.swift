import Foundation

enum Mode: UInt8, CaseIterable {
  case transparency = 2
  case off = 0
  case cancel = 1
  var title: String {
    switch self {
    case .transparency: return "Şeffaf"
    case .off: return "Kapalı"
    case .cancel: return "Gürültü engelleme"
    }
  }
}
struct Cell: Equatable {
  let percent: Int
  let charging: Bool
  init?(_ value: UInt8) {
    guard value & 127 <= 100 else { return nil }
    percent = Int(value & 127)
    charging = value & 128 != 0
  }
}

// Xiaomi companion protocol, SAFER+ E21 variant. Standard exponent and bias
// tables are generated from the base, and mixing uses four PHT layers.
enum Session {
  static let exp: [UInt8] = {
    var value = 1
    return (0..<256).map { _ in
      defer { value = value * 45 % 257 }
      return UInt8(truncatingIfNeeded: value)
    }
  }()
  static let log: [UInt8] = {
    var result = [UInt8](repeating: 0, count: 256)
    for (i, v) in exp.enumerated() { result[Int(v)] = UInt8(i) }
    return result
  }()
  static func reply(_ nonce: [UInt8]) -> [UInt8] {
    guard nonce.count == 16 else { return [] }
    var key = nonce
    key[15] ^= 6
    key.append(key.reduce(0, ^))
    let original: [UInt8] = (0..<16).map { [17, 34, 51, 51, 34, 17][$0 % 6] }
    var block = original
    let shuffle = [8, 11, 12, 15, 2, 1, 6, 5, 10, 9, 14, 13, 0, 7, 4, 3]
    for step in 0...16 {
      if step > 0 { key = key.map { ($0 << 3) | ($0 >> 5) } }
      for i in 0..<16 {
        let bias: UInt8 = step == 0 ? 0 : exp[Int(exp[(step * 17 + 18 + i) % 256])]
        let k = key[(step + i) % 17] &+ bias
        let outer = i % 4 == 0 || i % 4 == 3
        var v = block[i]
        if step == 4 { v = outer ? v ^ original[i] : v &+ original[i] }
        if step % 2 == 0 {
          v = outer ? v ^ k : v &+ k
          if step != 16 { v = (outer ? exp : log)[Int(v)] }
        } else {
          v = outer ? v &+ k : v ^ k
        }
        block[i] = v
      }
      if step % 2 == 1 {
        for layer in 0..<4 {
          if layer != 0 { block = shuffle.map { block[$0] } }
          for j in stride(from: 0, to: 16, by: 2) {
            block[j + 1] &+= block[j]
            block[j] &+= block[j + 1]
          }
        }
      }
    }
    return block
  }
}

struct Frame {
  let kind, op, seq: UInt8
  let status: UInt8?
  let data: [UInt8]
  static func packet(_ op: UInt8, _ seq: UInt8, _ data: [UInt8], answer: Bool = false) -> [UInt8] {
    let body: [UInt8] = (answer ? [0, seq] : [seq]) + data
    return [254, 220, 186, answer ? 4 : 196, op, 0, UInt8(body.count)] + body + [239]
  }
  func field(_ id: Int, wide: Bool = false) -> [UInt8]? {
    let width = wide ? 2 : 1
    var i = 0
    while i < data.count {
      let n = Int(data[i])
      i += 1
      guard n >= width, i + n <= data.count else { return nil }
      let tag = data[i..<(i + width)].reduce(0) { $0 * 256 + Int($1) }
      if tag == id { return Array(data[(i + width)..<(i + n)]) }
      i += n
    }
    return nil
  }
}

struct Stream {
  private var bytes = [UInt8]()
  mutating func feed(_ chunk: [UInt8]) -> [Frame] {
    bytes += chunk
    var frames = [Frame]()
    while bytes.count >= 7 {
      guard bytes.starts(with: [254, 220, 186]) else {
        bytes.removeFirst()
        continue
      }
      let n = Int(bytes[5]) * 256 + Int(bytes[6])
      let req = bytes[3] & 128 != 0
      guard n >= (req ? 1 : 2), n <= 4096 else {
        bytes.removeFirst()
        continue
      }
      guard bytes.count >= 8 + n else { break }
      guard bytes[7 + n] == 239 else {
        bytes.removeFirst()
        continue
      }
      let i = req ? 7 : 8
      frames.append(
        Frame(
          kind: bytes[3], op: bytes[4], seq: bytes[i], status: req ? nil : bytes[7],
          data: Array(bytes[(i + 1)..<(7 + n)])))
      bytes.removeFirst(n + 8)
    }
    return frames
  }
}
