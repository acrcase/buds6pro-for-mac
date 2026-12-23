import Foundation

@main struct Test {
  static func main() {
    let b = Buds()
    precondition(b.pose == .closed)
    b.connected = true
    precondition(b.pose == .closed)
    let both: [Cell?] = [Cell(90), Cell(85), nil]
    let leftOnly = Pose(left: false, right: true, open: false)
    let rightOnly = Pose(left: true, right: false, open: false)
    for (worn, docked, expected) in [
      (UInt8(8), UInt8(1), leftOnly), (UInt8(4), UInt8(2), rightOnly),
    ] {
      for value: UInt8? in [nil, 0, docked] {
        precondition(Buds.resolvePose(cells: both, placement: value, waiting: true) == .closed)
      }
      for value in [worn, worn | docked] {
        precondition(Buds.resolvePose(cells: both, placement: value, waiting: true) == expected)
        precondition(
          Buds.resolvePose(cells: [nil, nil, nil], placement: value, waiting: true) == expected)
      }
      precondition(
        Buds.resolvePose(cells: both, placement: worn | docked, waiting: false) == expected)
    }
    precondition(
      Buds.resolvePose(cells: [Cell(80), nil, nil], placement: nil, waiting: false) == leftOnly)
    precondition(
      Buds.resolvePose(cells: [nil, Cell(85), nil], placement: nil, waiting: false) == rightOnly)
    precondition(
      Buds.resolvePose(cells: both, placement: 12, waiting: true)
        == Pose(left: false, right: false, open: false))
    b.cells = [Cell(90), Cell(85), nil]
    precondition(b.pose == Pose(left: false, right: false, open: false))
    b.cells = [Cell(128 + 90), Cell(85), Cell(80)]
    precondition(b.pose == Pose(left: true, right: false, open: true))
    b.cells = [Cell(90), Cell(128 + 85), Cell(80)]
    precondition(b.pose == Pose(left: false, right: true, open: true))
    b.cells = [Cell(128 + 90), Cell(128 + 85), Cell(80)]
    precondition(b.pose == Pose(left: true, right: true, open: true))
    b.connected = false
    precondition(b.pose == .closed)
    print("Poses and single-bud reconnect sequences passed")
  }
}
