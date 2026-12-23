import Combine
import CoreBluetooth
import Foundation
import IOBluetooth

final class Buds: NSObject, ObservableObject, IOBluetoothRFCOMMChannelDelegate {
  @Published private(set) var requestingAccess = false
  @Published private(set) var permissionDenied = false
  private var started = false
  private var discovery = 0
  @Published private(set) var placement: UInt8?
  @Published private var waitingForPlacement = false
  var pose: Pose {
    guard connected else { return .closed }
    return Self.resolvePose(cells: cells, placement: placement, waiting: waitingForPlacement)
  }
  static func resolvePose(cells: [Cell?], placement: UInt8?, waiting: Bool) -> Pose {
    guard cells.count >= 3 else { return .closed }
    // On reconnect, the initial battery packet may list both buds even though
    // only one is out. Wait for the independent placement field before lifting.
    func inside(_ index: Int) -> Bool {
      if cells[index]?.charging == true { return true }
      let dock: UInt8 = index == 0 ? 2 : 1
      if let placement {
        if placement & (dock << 2) != 0 { return false }
        if placement & dock != 0 { return true }
      }
      return waiting || cells[index] == nil
    }
    // The case doesn't publish an independent lid angle. It stops reporting when closed.
    return Pose(left: inside(0), right: inside(1), open: cells[2] != nil)
  }
  @Published var connected = false
  @Published var working = false
  @Published var cells = [Cell?](repeating: nil, count: 3)
  @Published var lastCase: (Cell, Date)?
  private var lastDevice: String?
  @Published var mode: Mode?
  @Published var pending: Mode?
  @Published var message: String?
  @Published var systemLevel: Int?
  var trace: ((String) -> Void)?
  var visible = false
  private var channel: IOBluetoothRFCOMMChannel?
  private var parser = Stream()
  private var tick: Timer?
  private var nextCheck = Date.distantPast
  private var sequence: UInt8 = 0
  private var nonce = [UInt8]()
  private var trusted = false
  private var proved = false
  private var authenticated = false
  private var modelOK = false
  private var generation = 0
  private var action = 0
  private var readID: UInt8?
  private var writeID: UInt8?
  private var latestRead = Date.distantPast
  private var device: IOBluetoothDevice?
  var ready: Bool { connected && modelOK && mode != nil && channel != nil }
  func start() {
    started = true
    refresh()
    tick = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in self?.poll()
    }
  }
  func stop() {
    started = false
    discovery += 1
    requestingAccess = false
    tick?.invalidate()
    tick = nil
    reset()
  }
  private func poll() {
    if let device, device.isConnected() {
      if working || pending != nil { return }
      if ready {
        if Date().timeIntervalSince(latestRead) > (visible ? 9 : 55) { readStatus() }
        return
      }
    }
    if Date() >= nextCheck || (connected && device?.isConnected() != true) { refresh() }
  }
  func refresh() {
    guard !working, pending == nil, !requestingAccess, started else { return }
    if ready, device?.isConnected() == true {
      message = nil
      readStatus()
      return
    }
    if channel != nil || connected { reset() }
    requestingAccess = true
    discovery += 1
    let request = discovery
    // The system may wait for Bluetooth consent here. Keep the popover responsive.
    DispatchQueue.global(qos: .userInitiated).async {
      let target = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice])?.first {
        $0.name?.lowercased() == "redmi buds 6 pro" && $0.isConnected()
      }
      let denied = CBManager.authorization == .denied || CBManager.authorization == .restricted
      DispatchQueue.main.async {
        guard self.started, self.discovery == request else { return }
        self.requestingAccess = false
        self.permissionDenied = denied
        self.connect(target)
      }
    }
  }
  private func connect(_ found: IOBluetoothDevice?) {
    device = found
    waitingForPlacement = found != nil
    connected = device != nil
    guard let device else {
      message = nil
      nextCheck = Date().addingTimeInterval(permissionDenied ? 30 : 3)
      return
    }
    if lastDevice != device.addressString {
      lastCase = nil
      lastDevice = device.addressString
    }
    message = nil
    working = true
    // On Sequoia the FD2D entry can be absent from the cached service list.
    // Only use the documented 6 Pro channel for this specific paired model.
    var id: BluetoothRFCOMMChannelID = 24
    if let u = IOBluetoothSDPUUID(uuid16: 0xfd2d), let record = device.getServiceRecord(for: u) {
      var resolved: BluetoothRFCOMMChannelID = 0
      if record.getRFCOMMChannelID(&resolved) == 0, resolved > 0 { id = resolved }
    }
    let result = device.openRFCOMMChannelAsync(&channel, withChannelID: id, delegate: self)
    trace?("open \(id) requested \(result)")
    guard result == 0 else {
      fail()
      return
    }
    later(9) { if !$0.ready { $0.fail() } }
  }
  private func reset() {
    generation += 1
    let old = channel
    channel = nil
    old?.setDelegate(nil)
    old?.close()
    awaitingMode = false
    parser = Stream()
    sequence = 0
    trusted = false
    proved = false
    placement = nil
    waitingForPlacement = false
    authenticated = false
    modelOK = false
    working = false
    pending = nil
    mode = nil
    cells = [nil, nil, nil]
    systemLevel = nil
    writeID = nil
    readID = nil
  }
  private func fail() {
    reset()
    connected = device?.isConnected() == true
    message = connected ? "Xiaomi Earbuds açıksa kapatıp tekrar dene." : nil
    nextCheck = Date().addingTimeInterval(connected ? 45 : 3)
    if connected {
      later(0) { me in
        let token = me.generation
        DispatchQueue.global(qos: .utility).async {
          let level = Self.systemBattery()
          DispatchQueue.main.async { if token == me.generation { me.systemLevel = level } }
        }
      }
    }
  }
  private static func systemBattery() -> Int? {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
    process.arguments = ["SPBluetoothDataType", "-json"]
    process.standardOutput = pipe
    guard (try? process.run()) != nil,
      let data = try? pipe.fileHandleForReading.readToEnd(),
      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let rows = root["SPBluetoothDataType"] as? [[String: Any]]
    else { return nil }
    for row in rows {
      for item in row["device_connected"] as? [[String: Any]] ?? [] {
        if let info = item["Redmi Buds 6 Pro"] as? [String: Any],
          let s = info["device_batteryLevelMain"] as? String,
          let v = Int(s.filter { $0.isNumber }), v <= 100
        {
          return v
        }
      }
    }
    return nil
  }
  private func later(_ time: Double, _ work: @escaping (Buds) -> Void) {
    let token = generation
    DispatchQueue.main.asyncAfter(deadline: .now() + time) { [weak self] in
      guard let self, self.generation == token else { return }
      work(self)
    }
  }
  func rfcommChannelOpenComplete(_ c: IOBluetoothRFCOMMChannel!, status r: IOReturn) {
    guard c === channel else { return }
    trace?("opened \(r)")
    guard r == 0 else {
      fail()
      return
    }
    nonce = (0..<16).map { _ in UInt8.random(in: 0...255) }
    ask(0x50, [1] + nonce)
  }
  func rfcommChannelClosed(_ c: IOBluetoothRFCOMMChannel!) {
    if c === channel {
      trace?("closed")
      channel = nil
      fail()
    }
  }
  private func send(_ bytes: [UInt8]) {
    guard let c = channel else { return }
    var b = bytes
    let r = b.withUnsafeMutableBytes { c.writeSync($0.baseAddress, length: UInt16($0.count)) }
    trace?("sent \(bytes[4]) result \(r)")
    if r != 0 { fail() }
  }
  @discardableResult private func ask(_ op: UInt8, _ data: [UInt8]) -> UInt8 {
    let tag = sequence
    sequence &+= 1
    send(Frame.packet(op, tag, data))
    return tag
  }
  func rfcommChannelData(
    _ c: IOBluetoothRFCOMMChannel!, data p: UnsafeMutableRawPointer!, length: Int
  ) {
    guard c === channel, let p, length > 0 else { return }
    let frames = parser.feed(Array(UnsafeRawBufferPointer(start: p, count: length)))
    for f in frames where c === channel {
      trace?("rx \(f.op) n=\(f.data.count) status=\(String(describing:f.status))")
      receive(f)
    }
  }
  private func receive(_ f: Frame) {
    if authenticated, f.op == 244 || (f.op == 243 && f.status == 0),
      let raw = f.field(12, wide: true), raw.count == 1, raw[0] < 16
    {
      if placement != raw[0] { placement = raw[0] }
      if waitingForPlacement && (raw[0] & 0b1010 != 0) && (raw[0] & 0b0101 != 0) {
        waitingForPlacement = false
      }
      trace?("placement \(raw[0])")
    }
    if f.status == nil {
      var payload: [UInt8] = []
      if f.op == 0x50 {
        guard trusted, f.data.count == 17, f.data.first == 1 else {
          fail()
          return
        }
        payload = [1] + Session.reply(Array(f.data.dropFirst()))
        proved = true
      } else if f.op == 0x51 {
        guard trusted, proved, f.data == [1, 0] else {
          fail()
          return
        }
        payload = [1]
      }
      if f.kind & 64 != 0 { send(Frame.packet(f.op, f.seq, payload, answer: true)) }
      if f.op == 0x51 {
        authenticated = true
        later(0.22) { $0.readStatus() }
        // Some firmware only returns battery flags. Use those after the first
        // placement query has had time to complete, never before a new session.
        later(1.35) { if $0.waitingForPlacement { $0.waitingForPlacement = false } }
        later(1.4) { if !$0.ready { $0.readStatus() } }
      } else if authenticated {
        if f.op == 14, let v = f.field(0) { battery(v) }
        if (f.op == 244 && f.field(11, wide: true) != nil || f.op == 14 && f.field(0) == nil)
          && pending == nil
        {
          later(0.35) { if $0.pending == nil { $0.readMode() } }
        }
      }
      return
    }
    guard f.status == 0 else {
      if f.op == 8 && f.seq == writeID {
        pending = nil
        message = "Kulaklık mod değişimini reddetti."
      }
      return
    }
    if f.op == 0x50 && !trusted {
      guard f.seq == 0, f.data == [1] + Session.reply(nonce) else {
        fail()
        return
      }
      trusted = true
      ask(0x51, [1, 0])
      return
    }
    guard authenticated else { return }
    if f.op == 2 {
      if let id = f.field(3), id.count >= 4 {
        modelOK = id.starts(with: [39, 23, 80]) && [157, 158, 175].contains(id[3])
        trace?("6 Pro \(modelOK)")
        guard modelOK else {
          fail()
          return
        }
      }
      if let b = f.field(7) { battery(b) }
      if modelOK && mode != nil && working { working = false }
    } else if f.op == 243, f.seq == readID, let raw = f.field(11, wide: true), raw.count >= 2,
      let current = Mode(rawValue: raw[0])
    {
      awaitingMode = false
      if mode != current { mode = current }
      trace?("mode \(current.title)")
      if modelOK && working { working = false }
      if pending == current {
        pending = nil
        message = nil
        writeID = nil
      }
    } else if f.op == 8, f.seq == writeID {
      later(0.32) { $0.readMode() }
    }
  }
  private func battery(_ v: [UInt8]) {
    guard v.count >= 3 else { return }
    let next = v.prefix(3).map { Cell($0) }
    if cells != next { cells = next }
    if let box = cells[2] { lastCase = (box, Date()) }
    trace?("battery \(cells.map { $0?.percent ?? -1 })")
  }
  private func readMode() {
    guard authenticated else { return }
    if ready && awaitingMode && readID != nil && pending == nil { return }
    readID = ask(243, [0, 11])
    let request = readID
    later(4) { me in
      if me.readID == request && me.pending == nil && me.ready && me.awaitingMode { me.fail() }
    }
    awaitingMode = true
  }
  private var awaitingMode = false
  private func readStatus() {
    guard authenticated else { return }
    latestRead = Date()
    ask(2, [255, 255, 255, 255])
    later(0.21) { $0.readMode() }
    later(0.44) { if $0.authenticated && $0.pending == nil { $0.ask(243, [0, 12]) } }
  }
  // Only a user action reaches this write. Real-time noise mode attribute 4.
  func select(_ value: Mode) {
    guard ready, pending == nil, value != mode, device?.isConnected() == true else { return }
    message = nil
    pending = value
    readID = nil
    action += 1
    let token = action
    writeID = ask(8, [2, 4, value.rawValue])
    later(1.05) { if $0.action == token && $0.pending != nil { $0.readMode() } }
    later(3.2) {
      if $0.action == token && $0.pending != nil {
        $0.pending = nil
        $0.message = "Mod doğrulanamadı. Kulaklıkları takıp tekrar dene."
      }
    }
  }
}
