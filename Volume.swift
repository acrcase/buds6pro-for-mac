import AudioToolbox
import Combine
import CoreAudio
import Foundation

final class Volume: ObservableObject {
  enum Target: String, CaseIterable {
    case mac = "Mac"
    case buds = "Kulaklık"
  }
  struct Output: Equatable {
    var id: AudioDeviceID
    var selector: UInt32
    var elements: [UInt32]
    var level: Float
    var muted: Bool
    var active: Bool
    var running: Bool
  }
  @Published private(set) var outputs: [Target: Output] = [:]
  struct LevelMemory {
    private var levels = [Target: Float]()
    mutating func remember(_ item: Target, level: Float) {
      if level.isFinite && level > 0 && level <= 1 { levels[item] = level }
    }
    func restore(_ item: Target, current: Float) -> Float {
      if current > 0 { return current }
      return levels[item] ?? 0.06
    }
  }
  private var memory = LevelMemory()
  private var readback: DispatchWorkItem?
  private static let system = AudioObjectID(kAudioObjectSystemObject)
  private static let out = kAudioDevicePropertyScopeOutput
  private static func address(
    _ selector: UInt32, _ scope: UInt32 = kAudioObjectPropertyScopeGlobal, _ channel: UInt32 = 0
  ) -> AudioObjectPropertyAddress {
    .init(mSelector: selector, mScope: scope, mElement: channel)
  }
  private func read<T>(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress, _ value: T) -> T?
  {
    var a = address
    var x = value
    var size = UInt32(MemoryLayout<T>.size)
    guard AudioObjectHasProperty(id, &a) else { return nil }
    let result = withUnsafeMutableBytes(of: &x) {
      AudioObjectGetPropertyData(id, &a, 0, nil, &size, $0.baseAddress!)
    }
    return result == 0 ? x : nil
  }
  private func target(_ id: AudioObjectID) -> Target? {
    var key = Self.address(kAudioDevicePropertyStreams, Self.out)
    var n: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(id, &key, 0, nil, &n) == 0, n > 0 else { return nil }
    let bus = read(id, Self.address(kAudioDevicePropertyTransportType), UInt32(0))
    if bus == kAudioDeviceTransportTypeBuiltIn { return .mac }
    guard bus == kAudioDeviceTransportTypeBluetooth || bus == kAudioDeviceTransportTypeBluetoothLE
    else { return nil }
    var name: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout.size(ofValue: name))
    key = Self.address(kAudioObjectPropertyName)
    guard AudioObjectGetPropertyData(id, &key, 0, nil, &size, &name) == 0, let name,
      (name.takeRetainedValue() as String).lowercased() == "redmi buds 6 pro"
    else { return nil }
    return .buds
  }
  private func adjustable(_ id: UInt32, _ a: AudioObjectPropertyAddress) -> Bool {
    var key = a
    var yes: DarwinBoolean = false
    return AudioObjectHasProperty(id, &key) && AudioObjectIsPropertySettable(id, &key, &yes) == 0
      && yes.boolValue
  }
  func update() {
    let current = read(
      Self.system, Self.address(kAudioHardwarePropertyDefaultOutputDevice), UInt32(0))
    var list: [Target: Output] = [:]
    if let id = current, id != 0, let target = target(id) {
      let mute = read(id, Self.address(kAudioDevicePropertyMute, Self.out), UInt32(0)) == 1
      for (sel, channels) in [
        (kAudioHardwareServiceDeviceProperty_VirtualMainVolume, [UInt32(0)]),
        (kAudioDevicePropertyVolumeScalar, [0]), (kAudioDevicePropertyVolumeScalar, [1, 2]),
      ] {
        let fields = channels.map { Self.address(sel, Self.out, $0) }
        guard fields.allSatisfy({ adjustable(id, $0) }) else { continue }
        let values = fields.compactMap { read(id, $0, Float(0)) }
        guard values.count == fields.count, let v = values.max(), (0...1).contains(v) else {
          continue
        }
        if !mute { memory.remember(target, level: v) }
        list[target] = Output(
          id: id, selector: sel, elements: channels, level: v, muted: mute, active: id == current,
          running: read(id, Self.address(kAudioDevicePropertyDeviceIsRunningSomewhere), UInt32(0))
            == 1)
        break
      }
    }
    if outputs != list { outputs = list }
  }
  // Only while the panel is visible. These properties signal output activity,
  // never the audio stream itself. A normal Chrome tab has no player state.
  @Published private(set) var chromeRunning = false
  private var watchChrome = false
  private var monitoring = false
  private var observations:
    [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []

  func observeActivity(chrome: Bool) {
    stopObserving()
    monitoring = true
    watchChrome = chrome
    observe(Self.system, kAudioHardwarePropertyDefaultOutputDevice, rebuild: true)
    if let id = outputs[.buds]?.id {
      observe(id, kAudioDevicePropertyDeviceIsRunningSomewhere)
    }
    if chrome {
      observe(Self.system, kAudioHardwarePropertyProcessObjectList, rebuild: true)
      for id in chromeProcesses() { observe(id, kAudioProcessPropertyIsRunningOutput) }
      updateChrome()
    }
  }
  private func observe(_ id: AudioObjectID, _ selector: UInt32, rebuild: Bool = false) {
    var key = Self.address(selector)
    let callback: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
      guard let self, self.monitoring else { return }
      if rebuild {
        self.update()
        self.observeActivity(chrome: self.watchChrome)
      } else if selector == kAudioProcessPropertyIsRunningOutput {
        self.updateChrome()
      } else {
        self.update()
      }
    }
    if AudioObjectAddPropertyListenerBlock(id, &key, .main, callback) == noErr {
      observations.append((id, key, callback))
    }
  }
  func stopObserving() {
    monitoring = false
    for (id, key, callback) in observations {
      var address = key
      AudioObjectRemovePropertyListenerBlock(id, &address, .main, callback)
    }
    observations.removeAll()
    if chromeRunning { chromeRunning = false }
  }
  private func chromeProcesses() -> [AudioObjectID] {
    var key = Self.address(kAudioHardwarePropertyProcessObjectList)
    var bytes: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(Self.system, &key, 0, nil, &bytes) == noErr,
      bytes > 0
    else { return [] }
    var ids = [AudioObjectID](repeating: 0, count: Int(bytes) / MemoryLayout<AudioObjectID>.stride)
    guard AudioObjectGetPropertyData(Self.system, &key, 0, nil, &bytes, &ids) == noErr else {
      return []
    }
    return ids.filter { id in
      var identifier: Unmanaged<CFString>?
      var length = UInt32(MemoryLayout.size(ofValue: identifier))
      var prop = Self.address(kAudioProcessPropertyBundleID)
      guard AudioObjectGetPropertyData(id, &prop, 0, nil, &length, &identifier) == noErr,
        let identifier
      else { return false }
      let name = identifier.takeRetainedValue() as String
      return name == "com.google.Chrome" || name.hasPrefix("com.google.Chrome.")
    }
  }
  private func updateChrome() {
    let running = observations.contains { id, key, _ in
      key.mSelector == kAudioProcessPropertyIsRunningOutput && read(id, key, UInt32(0)) == 1
    }
    if chromeRunning != running { chromeRunning = running }
  }
  private func current(_ device: Output) -> Bool {
    read(Self.system, Self.address(kAudioHardwarePropertyDefaultOutputDevice), UInt32(0))
      == device.id
  }
  private func verify() {
    readback?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.update() }
    readback = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
  }
  private func writeMute(_ device: Output, _ muted: Bool) -> Bool {
    var field = Self.address(kAudioDevicePropertyMute, Self.out)
    var value: UInt32 = muted ? 1 : 0
    return adjustable(device.id, field)
      && AudioObjectSetPropertyData(
        device.id, &field, 0, nil, 4, &value) == noErr
  }
  private func write(_ level: Float, to device: Output) -> Bool {
    var value = level
    for element in device.elements {
      var field = Self.address(device.selector, Self.out, element)
      if AudioObjectSetPropertyData(device.id, &field, 0, nil, 4, &value) != noErr { return false }
    }
    return true
  }
  func change(_ item: Target, _ input: Float) {
    guard let device = outputs[item], current(device), input.isFinite else {
      update()
      return
    }
    let level = max(0, min(1, input))
    if !device.muted { memory.remember(item, level: device.level) }
    guard write(level, to: device) else {
      update()
      return
    }
    if device.muted && level > 0 { _ = writeMute(device, false) }
    memory.remember(item, level: level)
    var next = device
    next.level = level
    if level > 0 { next.muted = false }
    if next != device { outputs[item] = next }
    verify()
  }
  func toggleMute(_ item: Target) {
    guard let device = outputs[item], current(device) else {
      update()
      return
    }
    if device.muted || device.level <= 0 {
      let level = memory.restore(item, current: device.level)
      change(item, level)
    } else {
      memory.remember(item, level: device.level)
      if writeMute(device, true) {
        outputs[item]?.muted = true
        verify()
      } else {
        change(item, 0)
      }
    }
  }
}
