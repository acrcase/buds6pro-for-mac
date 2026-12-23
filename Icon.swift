import AppKit

let product = NSImage(contentsOfFile: "Buds.png")!
let rect = NSRect(x: 100, y: 100, width: 824, height: 824)
let rep = NSBitmapImageRep(
  bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4,
  hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let card = NSBezierPath(roundedRect: rect, xRadius: 185, yRadius: 185)
func shade(_ radius: CGFloat, _ offset: CGFloat) {
  let shadow = NSShadow()
  shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
  shadow.shadowBlurRadius = radius
  shadow.shadowOffset = NSSize(width: 0, height: offset)
  shadow.set()
}
NSGraphicsContext.saveGraphicsState()
shade(24, -12)
NSColor.systemBlue.setFill()
card.fill()
NSGraphicsContext.restoreGraphicsState()
NSGradient(colors: [
  NSColor(red: 0.31, green: 0.83, blue: 1, alpha: 1),
  NSColor(red: 0, green: 0.41, blue: 0.99, alpha: 1),
  NSColor(red: 0.13, green: 0.17, blue: 0.68, alpha: 1),
])!.draw(in: card, angle: -75)
card.addClip()
NSColor.white.withAlphaComponent(0.23).setStroke()
for r in [335, 397, 460] {
  let ring = NSBezierPath(ovalIn: NSRect(x: 512 - r, y: 512 - r, width: 2 * r, height: 2 * r))
  ring.lineWidth = 7
  ring.stroke()
}
shade(26, -20)
product.draw(in: NSRect(x: 220, y: 244, width: 584, height: 536))
try rep.representation(using: .png, properties: [:])!.write(
  to: URL(fileURLWithPath: CommandLine.arguments[1]))
