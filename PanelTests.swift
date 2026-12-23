import AppKit
import SwiftUI

@main struct PanelTests {
  @MainActor static func main() {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.accessory)
    var memory = Volume.LevelMemory()
    memory.remember(.buds, level: 0.47)
    memory.remember(.mac, level: 0.26)
    memory.remember(.buds, level: 0)
    precondition(memory.restore(.buds, current: 0) == 0.47)
    precondition(memory.restore(.mac, current: 0) == 0.26)
    precondition(memory.restore(.buds, current: 0.60) == 0.60)
    for (level, count) in [(Float(0), 0), (0.1, 1), (0.5, 2), (1, 3)] {
      precondition((0..<3).filter { Pulses.strength(level, $0) > 0 }.count == count)
    }
    let buds = Buds()
    let volume = Volume()
    let media = Media()
    buds.connected = true
    buds.cells = [Cell(80), Cell(75), nil]
    volume.update()
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 366, height: 510),
      styleMask: .borderless, backing: .buffered, defer: false)
    window.alphaValue = 0
    var measured = CGFloat.zero
    var samples = [CGFloat]()
    let view = Panel(
      buds: buds, volume: volume, media: media, options: {},
      resize: { height in
        measured = height
        samples.append(height)
        DispatchQueue.main.async { window.setContentSize(NSSize(width: 366, height: height)) }
      })
    let host = NSHostingController(rootView: view)
    host.sizingOptions = []
    window.contentViewController = host
    window.orderFront(nil)
    func height() -> CGFloat {
      RunLoop.main.run(until: Date().addingTimeInterval(0.55))
      print("height", measured, window.frame.height)
      precondition(abs(measured - window.frame.height) < 1)
      return measured
    }
    let empty = height()
    media.folded = true
    let small = height()
    precondition(small < empty && small > 300)
    media.songs = [
      Song(id: .spotify, name: "Test", artist: "A", playing: true, seconds: 5, duration: 120)
    ]
    media.folded = false
    let one = height()
    precondition(one > empty)
    // An oversize album background must not intercept clicks above its card.
    func slider(in view: NSView) -> NSSlider? {
      if let found = view as? NSSlider { return found }
      for child in view.subviews {
        if let result = slider(in: child) { return result }
      }
      return nil
    }
    func checkSlider() {
      guard !volume.outputs.isEmpty, let frame = host.view.superview else { return }
      guard let control = slider(in: host.view) else { fatalError("Missing volume slider") }
      let point = control.convert(
        NSPoint(x: control.bounds.midX, y: control.bounds.midY), to: frame)
      guard let target = frame.hitTest(point),
        target === control || target.isDescendant(of: control)
      else { fatalError("Volume slider covered by another view") }
      print("Volume slider receives pointer input")
    }
    checkSlider()
    media.songs[0].art = NSImage(contentsOfFile: "Buds.png")!
    precondition(height() == one)
    checkSlider()
    // Verify actual Core Animation layers, with a simulated track and no transport calls.
    func pulseCount(_ layer: CALayer?) -> Int {
      guard let layer else { return 0 }
      return (layer.animation(forKey: "pulse") == nil ? 0 : 1)
        + (layer.sublayers ?? []).reduce(0) { $0 + pulseCount($1) }
    }
    if let output = volume.outputs[.buds], output.level > 0, !output.muted,
      !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    {
      precondition(pulseCount(host.view.layer) > 0)
      let start = CACurrentMediaTime()
      media.anticipateToggle(.spotify)
      while pulseCount(host.view.layer) != 0 && CACurrentMediaTime() - start < 0.15 {
        RunLoop.main.run(until: Date().addingTimeInterval(0.005))
      }
      precondition(pulseCount(host.view.layer) == 0)
      print("Pulse layers removed in ms:", Int((CACurrentMediaTime() - start) * 1000))
      media.anticipateToggle(.spotify)
      RunLoop.main.run(until: Date().addingTimeInterval(0.14))
      precondition(pulseCount(host.view.layer) > 0)
    }
    let sample = NSImage(size: NSSize(width: 120, height: 120))
    sample.lockFocus()
    NSColor.systemOrange.setFill()
    NSRect(x: 0, y: 0, width: 120, height: 120).fill()
    sample.unlockFocus()
    media.songs[0] = Song(
      id: .spotify, name: "Next track", artist: "Test", playing: true, seconds: 0, duration: 185,
      url: URL(string: "https://example.invalid/art"))
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    media.songs[0].art = sample
    for _ in 0..<26 {
      RunLoop.main.run(until: Date().addingTimeInterval(0.02))
      precondition(measured == one, "Track transition changed the card height")
    }
    print("Delayed cover, track transition and stable card height OK")
    checkSlider()
    media.songs.append(
      Song(id: .youtube, name: "B", artist: "B", playing: false, seconds: 1, duration: 200))
    let two = height()
    precondition(two >= one)
    let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    for folded in [true, false] {
      samples.removeAll()
      media.folded = folded
      precondition(height() == (folded ? small : two))
      if !reduceMotion {
        let steps = samples.filter { $0 > small && $0 < two }
        print("Transition steps", steps)
        precondition(steps.count >= 2, "Expected intermediate card heights")
        precondition(steps == (folded ? steps.sorted(by: >) : steps.sorted()), "Panel bounced")
      }
    }
    func model(_ v: NSView) -> NSView? {
      if v is BudScene { return v }
      for child in v.subviews {
        if let found = model(child) { return found }
      }
      return nil
    }
    func offsetFromTop() -> CGFloat {
      guard let scene = model(host.view) else { fatalError("Missing earbud view") }
      let rect = scene.convert(scene.bounds, to: nil)
      return window.contentLayoutRect.height - rect.maxY
    }
    let anchor = offsetFromTop()
    media.songs[0].name = String(repeating: "Uzun başlık ", count: 10)
    for index in 0..<10 {
      media.folded.toggle()
      let end = Date().addingTimeInterval(index < 6 ? 0.085 : 0.20)
      repeat {
        RunLoop.main.run(until: Date().addingTimeInterval(0.008))
        precondition(abs(offsetFromTop() - anchor) < 1, "Panel content moved during fold")
      } while Date() < end
    }
    precondition(height() == two)
    checkSlider()
    print("Panel resize and top alignment OK")
  }
}
