import AppKit
import SceneKit

@main struct Check {
  @MainActor static func main() {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.accessory)
    let view = BudScene(frame: NSRect(x: 0, y: 0, width: 334, height: 158))
    let outside = Pose(left: false, right: false, open: false)
    view.update(outside, reduce: false, live: true)
    let model = view.scene!.rootNode.childNodes[0]
    let left = model.childNodes[1]
    let right = model.childNodes[2]
    func advance(_ time: Double) {
      SCNTransaction.flush()
      RunLoop.main.run(until: Date().addingTimeInterval(time))
    }
    func report() { print(left.position, right.position) }
    report()
    precondition(abs(left.position.x + 3.59) < 0.01 && abs(right.position.x - 3.59) < 0.01)
    view.update(Pose(left: true, right: false, open: true), reduce: false, live: true)
    advance(0.42)
    report()
    precondition(abs(left.position.x + 1.27) < 0.01 && left.position.y > 1.5)
    advance(0.65)
    report()
    precondition(left.position.y < 0 && right.position.y > 2)
    view.update(outside, reduce: false, live: true)
    advance(0.16)
    report()
    precondition(abs(left.position.x + 1.27) < 0.01 && left.position.y > 1.5)
    advance(0.66)
    report()
    precondition(abs(left.position.x + 3.59) < 0.01 && abs(right.position.x - 3.59) < 0.01)
    print("Initial placement, lift and docking OK")
  }
}
