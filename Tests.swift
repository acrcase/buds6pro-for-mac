import Foundation

@main struct Tests {
  static func main() {
    func hex(_ s: String) -> [UInt8] { s.split(separator: " ").map { UInt8($0, radix: 16)! } }
    let result = Session.reply(hex("21 0a f0 f8 a4 52 b4 86 ed d4 15 64 2a 0c 96 88"))
    print(result.map { String(format: "%02x", $0) }.joined(separator: " "))
    precondition(result == hex("b5 fd 4c b7 7c c5 de be 13 05 fa e1 61 6e 69 83"))
    let mode = hex("fe dc ba 04 f3 00 07 00 05 04 00 0b 01 00 ef")
    var stream = Stream()
    precondition(stream.feed([123, 253] + mode.prefix(7)).isEmpty)
    let frames = stream.feed(Array(mode.dropFirst(7)) + mode)
    precondition(frames.count == 2 && frames[0].field(11, wide: true) == [1, 0])
    precondition(Cell(255) == nil && Cell(228)?.percent == 100 && Cell(128)?.charging == true)
    print("OK")
  }
}
