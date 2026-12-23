import AppKit
import SceneKit
import SwiftUI

struct Pose: Equatable {
  var left, right, open: Bool  // true when a bud is docked
  static let closed = Pose(left: true, right: true, open: false)
}

private typealias V = SCNVector3
private func material(_ color: NSColor, _ shine: CGFloat = 0.6) -> SCNMaterial {
  let m = SCNMaterial()
  m.lightingModel = .phong
  m.diffuse.contents = color
  m.ambient.contents = color
  m.specular.contents = NSColor(white: shine, alpha: 1)
  m.shininess = 0.44
  m.isDoubleSided = true
  return m
}
private func pearl(_ value: CGFloat) -> NSColor {
  NSColor(red: value * 0.978, green: value * 0.985, blue: value, alpha: 1)
}

extension SCNNode {
  @discardableResult fileprivate func add(
    _ geo: SCNGeometry?, _ m: SCNMaterial?, _ p: V = V(0, 0, 0)
  ) -> SCNNode {
    let child = SCNNode()
    if let m { geo?.materials = [m] }
    child.geometry = geo
    child.position = p
    addChildNode(child)
    return child
  }
  @discardableResult fileprivate func oval(_ radii: V, _ color: SCNMaterial, _ position: V)
    -> SCNNode
  {
    let sphere = SCNSphere(radius: 1)
    sphere.segmentCount = 32
    let n = add(sphere, color, position)
    n.scale = radii
    return n
  }
  @discardableResult fileprivate func rounded(
    _ x: CGFloat, _ y: CGFloat, _ z: CGFloat, _ r: CGFloat, _ m: SCNMaterial, _ p: V
  ) -> SCNNode {
    let b = SCNBox(width: x, height: y, length: z, chamferRadius: r)
    b.chamferSegmentCount = 6
    return add(b, m, p)
  }
}

// A stack of superellipses. Normals are smoothed across each shell's shoulders.
private func shell(_ profile: [(Float, Float)], power: Float = 0.72) -> SCNGeometry {
  var points = [SIMD3<Float>]()
  var indices = [Int32]()
  let n = 64
  for (row, p) in profile.enumerated() {
    for i in 0..<n {
      let a = 2 * Float.pi * Float(i) / Float(n)
      func curve(_ v: Float) -> Float { copysign(pow(abs(v), power), v) }
      points.append(.init(2.66 * p.1 * curve(cos(a)), p.0, 1.24 * p.1 * curve(sin(a))))
      if row > 0 {
        let b = Int32(row * n + i)
        let c = Int32(row * n + (i + 1) % n)
        let step = Int32(n)
        indices += [b - step, b, c, c, c - step, b - step]
      }
    }
  }
  let normals: [V] = points.indices.map { i in
    let next = points[i % n == n - 1 ? i - n + 1 : i + 1]
    let prev = points[i % n == 0 ? i + n - 1 : i - 1]
    let up = points[i + n < points.count ? i + n : i]
    let down = points[i >= n ? i - n : i]
    let v = simd_normalize(simd_cross(up - down, next - prev))
    return V(v.x, v.y, v.z)
  }
  return SCNGeometry(
    sources: [
      SCNGeometrySource(vertices: points.map { V($0.x, $0.y, $0.z) }),
      SCNGeometrySource(normals: normals),
    ], elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
}

// A continuous contoured liner. The recesses are part of its surface, so
// the side walls and floors stay visible from oblique viewing angles.
private func liner(lid: Bool) -> SCNGeometry {
  let rows = 44
  let cols = 144
  var points = [SIMD3<Float>]()
  var indices = [Int32]()
  var colors = [SIMD4<Float>]()
  for row in 0...rows {
    let r = max(0.0001, Float(row) / Float(rows)) * (lid ? 0.967 : 0.956)
    for i in 0..<cols {
      let angle = 2 * Float.pi * Float(i) / Float(cols)
      func curve(_ value: Float) -> Float { copysign(pow(abs(value), 0.72), value) }
      let x = 2.66 * r * curve(cos(angle))
      let z = 1.24 * r * curve(sin(angle))
      let a = (abs(x) - 1.19) / 1.15
      let b = z / 1.035
      let edge = min(1, max(0, (0.944 - r) * 14))
      let bowl = (sqrt(max(0, 1 - a * a - b * b) + 0.025) - 0.1581) * 1.15 * edge
      let stemX = (abs(x) - 1.67) / 0.39
      let stemZ = (z - 0.12) / 0.44
      let pocket: Float = lid ? 0 : max(0, 1 - stemX * stemX - stemZ * stemZ)
      let depth = bowl * (lid ? 0.78 : 0.70) + pocket * 0.92
      let y: Float = lid ? 0.039 + depth : -0.017 + 0.068 * edge - depth
      points.append(.init(x, y, z))
      let shade = max(0.33, 1 - bowl * (lid ? 0.084 : 0.18) - pocket * 0.43)
      colors.append(.init(shade, shade, shade, 1))
      if row > 0 {
        let b = Int32(row * cols + i)
        let c = Int32(row * cols + (i + 1) % cols)
        let step = Int32(cols)
        if lid {
          indices += [b - step, b, c, c, c - step, b - step]
        } else {
          indices += [b - step, c, b, c, b - step, c - step]
        }
      }
    }
  }
  let normals: [V] = points.indices.map { i in
    let next = points[i % cols == cols - 1 ? i - cols + 1 : i + 1]
    let prev = points[i % cols == 0 ? i + cols - 1 : i - 1]
    let out = points[i + cols < points.count ? i + cols : i]
    let inner = points[i >= cols ? i - cols : i]
    let n =
      i < cols * 2
      ? SIMD3<Float>(0, lid ? -1 : 1, 0)
      : simd_normalize(simd_cross(out - inner, next - prev)) * (lid ? Float(1) : -1)
    return V(n.x, n.y, n.z)
  }
  let ao = SCNGeometrySource(
    data: colors.withUnsafeBytes { Data($0) }, semantic: .color,
    vectorCount: colors.count, usesFloatComponents: true, componentsPerVector: 4,
    bytesPerComponent: 4, dataOffset: 0, dataStride: 16)
  return SCNGeometry(
    sources: [
      SCNGeometrySource(vertices: points.map { V($0.x, $0.y, $0.z) }),
      SCNGeometrySource(normals: normals), ao,
    ], elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
}

final class BudScene: SCNView {
  private let model = SCNNode(), hinge = SCNNode()
  private let earbuds = [SCNNode(), SCNNode()]
  private var pose = Pose.closed
  private var previousLive: Bool?
  private var motion = true
  private var initialized = false
  private var anchor: NSPoint?
  var rest: ((Bool) -> Void)?
  private var settling: DispatchWorkItem?
  private func hideWaves(for duration: Double?) {
    settling?.cancel()
    rest?(false)
    guard let duration else { return }
    let item = DispatchWorkItem { [weak self] in self?.rest?(true) }
    settling = item
    DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: item)
  }
  private var travelUntil: TimeInterval = 0
  private var movingUntil = [0.0, 0.0]
  private var revision = 0
  private var lastFrame: TimeInterval = 0
  private let plastic = material(pearl(0.91), 0.63), bright = material(pearl(0.97), 0.78)
  private let steel = material(NSColor(red: 0.54, green: 0.58, blue: 0.66, alpha: 1), 0.98)
  private let rubber = material(pearl(0.77), 0.22), black = material(pearl(0.09), 0.12)
  private let led = SCNMaterial()
  override init(frame: NSRect, options: [String: Any]? = nil) {
    super.init(frame: frame, options: options)
    let stage = SCNScene()
    scene = stage
    backgroundColor = .clear
    rendersContinuously = false
    isPlaying = false
    preferredFramesPerSecond = 30
    antialiasingMode = .multisampling2X
    allowsCameraControl = false
    let root = stage.rootNode
    root.addChildNode(model)
    let eye = root.add(nil, nil, V(0, 5.8, 25))
    let lens = SCNCamera()
    lens.usesOrthographicProjection = true
    lens.orthographicScale = 4.28
    lens.zNear = 1
    lens.zFar = 50
    eye.camera = lens
    eye.look(at: V(0, 0, 0))
    pointOfView = eye
    func light(_ type: SCNLight.LightType, _ p: V, _ strength: CGFloat, _ color: NSColor) {
      let node = root.add(nil, nil, p)
      let l = SCNLight()
      l.type = type
      l.intensity = strength
      l.color = color
      node.light = l
      if type != .ambient { node.look(at: V(0, 0, 0)) }
    }
    light(.ambient, V(0, 0, 0), 475, pearl(0.98))
    light(.directional, V(-4, 7, 5), 720, .white)
    light(.directional, V(6, 1, 3), 290, NSColor(red: 0.8, green: 0.9, blue: 1, alpha: 1))
    light(.directional, V(1, 5, -4), 800, .white)
    buildCase()
    for (index, ear) in earbuds.enumerated() {
      buildEar(ear, index == 0 ? -1 : 1)
      model.addChildNode(ear)
    }

  }
  required init?(coder: NSCoder) { fatalError() }
  private func buildCase() {
    let origin = V(0, -0.91, 0)
    let base = model.add(nil, nil, origin)
    base.add(
      shell([
        (-2.58, 0.001), (-2.57, 0.34), (-2.51, 0.55), (-2.37, 0.71), (-2.18, 0.84), (-1.95, 0.92),
        (-1.7, 0.967), (-1.32, 0.991), (-0.8, 1), (-0.11, 1), (-0.045, 0.994), (-0.018, 0.978),
        (-0.018, 0.956),
      ]), plastic)
    base.add(liner(lid: false), material(pearl(0.91), 0.23))
    base.rounded(1.07, 0.092, 0.038, 0.019, rubber, V(0, -0.39, 1.246))
    led.lightingModel = .constant
    led.diffuse.contents = NSColor.white
    base.rounded(0.94, 0.052, 0.036, 0.018, led, V(0, -0.39, 1.273))
    base.addChildNode(hinge)
    hinge.position = V(0, 0, -1.18)
    let cap = hinge.add(nil, nil, V(0, 0, 1.18))
    cap.add(
      shell([
        (0.025, 0.947), (0.025, 0.98), (0.052, 0.994), (0.12, 1), (0.42, 0.988), (0.74, 0.94),
        (0.96, 0.873), (1.1, 0.785), (1.19, 0.67), (1.24, 0.47), (1.25, 0.001),
      ]), bright)
    cap.add(liner(lid: true), material(pearl(0.89), 0.23))
    cap.add(shell([(0.025, 0.971), (0.037, 0.953), (0.039, 0.938)]), plastic)
    base.rounded(2.6, 0.14, 0.16, 0.06, steel, V(0, 0, -1.146))
  }
  private func buildEar(_ ear: SCNNode, _ side: CGFloat) {
    ear.oval(V(0.85, 0.83, 0.82), plastic, V(side * 0.078, 0, 0))
    ear.oval(V(0.70, 0.72, 0.45), bright, V(side * 0.17, 0, 0.31))
    let tip = ear.add(nil, nil, V(-side * 0.68, -0.18, 0.10))
    tip.eulerAngles.y = side * 0.73
    tip.eulerAngles.z = side * 0.35
    tip.oval(V(0.44, 0.48, 0.48), steel, V(0, 0, 0))
    tip.oval(V(0.50, 0.59, 0.58), material(pearl(0.88), 0.16), V(-side * 0.23, 0, 0))
    tip.oval(V(0.20, 0.38, 0.38), rubber, V(-side * 0.57, 0, 0))
    tip.oval(V(0.071, 0.245, 0.245), material(pearl(0.30), 0.11), V(-side * 0.745, 0, 0))
    let stem = ear.add(nil, nil, V(side * 0.51, -1.035, 0.22))
    stem.rounded(0.546, 2.63, 0.59, 0.265, plastic, V(0, 0, 0))
    stem.rounded(0.395, 2.32, 0.13, 0.064, material(pearl(0.79), 0.91), V(0, -0.042, 0.269))
    stem.rounded(0.35, 2.26, 0.126, 0.06, bright, V(0, -0.042, 0.28))
    stem.oval(V(0.056, 0.14, 0.034), black, V(0, 0.845, 0.334))
    stem.oval(V(0.054, 0.052, 0.034), black, V(0, -0.93, 0.336))
    ear.oval(V(0.107, 0.048, 0.04), black, V(side * 0.56, 0.43, 0.522))
  }
  private func transaction(_ t: Double, _ work: () -> Void) {
    SCNTransaction.begin()
    SCNTransaction.animationDuration = motion ? t : 0
    SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    work()
    SCNTransaction.commit()
    needsDisplay = true
  }
  private func after(_ t: Double, _ work: @escaping (BudScene) -> Void) {
    let id = revision
    DispatchQueue.main.asyncAfter(deadline: .now() + t) { [weak self] in
      guard let self, id == self.revision else { return }
      work(self)
    }
  }
  func update(_ p: Pose, reduce: Bool, live: Bool) {
    motion = !reduce
    if previousLive != live {
      previousLive = live
      led.diffuse.contents = live ? NSColor(red: 0.46, green: 1, blue: 0.82, alpha: 1) : pearl(0.62)
    }
    if !initialized || p != pose { setPose(p, animated: initialized && motion) }
    initialized = true
  }
  private func setPose(_ p: Pose, animated: Bool) {
    revision += 1
    let previous = pose
    pose = p
    transaction(animated ? 0.45 : 0) {
      model.position.y = p.left && p.right ? (p.open ? 0.92 : 1.45) : 0
      model.scale = p.left && p.right ? V(1.13, 1.13, 1.13) : V(1, 1, 1)
    }
    // The stem bottom sits 2.35 units below the bud. Raise it clear of
    // the lip at y = -0.91 before tilting, moving sideways or moving forward.
    let now = CACurrentMediaTime()
    let changed = previous.left != p.left || previous.right != p.right
    let inTransit = now < travelUntil
    let delay = animated && changed && !previous.open && !inTransit ? 0.29 : 0
    if !animated {
      travelUntil = 0
      transaction(0) { hinge.eulerAngles.x = p.open ? -1.83 : 0 }
    } else if p.open || changed || inTransit {
      transaction(0.28) { hinge.eulerAngles.x = -1.83 }
    }
    for i in 0...1 {
      let docked = i == 0 ? p.left : p.right
      let wasDocked = i == 0 ? previous.left : previous.right
      if animated && docked == wasDocked && now >= movingUntil[i] { continue }
      let side: CGFloat = i == 0 ? -1 : 1
      func position(_ scene: BudScene, raised: Bool, outside: Bool, duration: Double) {
        scene.transaction(duration) {
          let ear = scene.earbuds[i]
          ear.position =
            outside
            ? V(side * 3.59, 2.19, 0.5)
            : V(side * 1.27, raised ? 1.69 : -0.72, -0.18)
          ear.eulerAngles = outside ? V(-0.09, side * 0.16, side * 0.23) : V(0, 0, 0)
          ear.scale = outside ? V(1, 1, 1) : V(0.89, 0.89, 0.89)
        }
      }
      if !animated {
        position(self, raised: false, outside: !docked, duration: 0)
        continue
      }
      let start = delay + Double(i) * 0.035
      after(start) { position($0, raised: true, outside: false, duration: 0.29) }
      after(start + 0.30) { position($0, raised: false, outside: !docked, duration: 0.32) }
      movingUntil[i] = now + start + 0.64
      travelUntil = max(travelUntil, movingUntil[i])
    }
    if animated && (changed || inTransit) {
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        self.hideWaves(for: max(0, self.travelUntil - CACurrentMediaTime()))
      }
    }
    if animated && !p.open {
      after(max(0, travelUntil - now)) { s in
        s.transaction(0.32) { s.hinge.eulerAngles.x = 0 }
      }
    }
  }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
  private func tilt(_ e: NSEvent) {
    guard motion, let anchor, e.timestamp - lastFrame >= 1.0 / 30.0, bounds.width > 0,
      bounds.height > 0
    else { return }
    lastFrame = e.timestamp
    let p = e.locationInWindow
    let x = max(-1, min(1, (p.x - anchor.x) / bounds.midX))
    let y = max(-1, min(1, (p.y - anchor.y) / bounds.midY))
    transaction(0.14) {
      model.eulerAngles = V(-y * 0.35, x * 1.08, -x * 0.048)
      hinge.eulerAngles.x =
        pose.open ? -1.83 - y * 0.68 : min(0, -y * 1.5)
    }
  }
  override func mouseDown(with e: NSEvent) {
    guard CACurrentMediaTime() >= travelUntil else { return }
    hideWaves(for: nil)
    anchor = e.locationInWindow
    NSCursor.closedHand.set()
  }
  override func mouseDragged(with e: NSEvent) { tilt(e) }
  override func mouseUp(with e: NSEvent) {
    guard anchor != nil else { return }
    NSCursor.openHand.set()
    let click =
      anchor.map { hypot(e.locationInWindow.x - $0.x, e.locationInWindow.y - $0.y) < 4 } ?? false
    anchor = nil
    settle()
    hideWaves(for: click ? 0.05 : 0.39)
    if motion && click {
      let rest: CGFloat = pose.open ? -1.83 : 0
      let a = CAKeyframeAnimation(keyPath: "eulerAngles.x")
      a.values = [
        rest, rest + (pose.open ? 0.51 : -1.52), rest, rest + (pose.open ? -0.16 : -0.24), rest,
      ]
      a.duration = 0.82
      a.calculationMode = .cubic
      hinge.addAnimation(a, forKey: "lid")
    }
  }
  private func settle() {
    transaction(0.38) {
      model.eulerAngles = V(0, 0, 0)
      hinge.eulerAngles.x = pose.open ? -1.83 : 0
    }
  }
}
struct BudModel: NSViewRepresentable {
  let pose: Pose
  let reduced: Bool
  let connected: Bool
  var rest: ((Bool) -> Void)? = nil
  func makeNSView(context: Context) -> BudScene {
    BudScene(frame: NSRect(x: 0, y: 0, width: 332, height: 158))
  }
  func updateNSView(_ view: BudScene, context: Context) {
    view.rest = rest
    view.update(pose, reduce: reduced, live: connected)
  }
  static func dismantleNSView(_ view: BudScene, coordinator: ()) { view.scene = nil }
}
