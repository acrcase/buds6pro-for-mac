import AppKit
import Carbon.HIToolbox
import Combine
import CoreFoundation
import ImageIO

enum Player: String, CaseIterable {
  case spotify = "com.spotify.client"
  case music = "com.apple.Music"
  case youtube = "com.google.Chrome"
  var label: String {
    switch self {
    case .spotify: return "Spotify"
    case .music: return "Müzik"
    case .youtube: return "YouTube"
    }
  }
  var icon: NSImage? {
    NSWorkspace.shared.urlForApplication(withBundleIdentifier: rawValue).map {
      NSWorkspace.shared.icon(forFile: $0.path)
    }
  }
}
enum Transport: String {
  case back = "Prev"
  case play = "PlPs"
  case next = "Next"
}
struct Song: Identifiable {
  let id: Player
  var name: String
  var artist: String
  var playing: Bool
  var seconds: Double
  var duration: Double
  var time = Date()
  var url: URL?
  var art: NSImage?
  var video: YouTubeVideo?
  var videoID: String?
  func position(at fraction: Double) -> Double? {
    guard fraction.isFinite, duration.isFinite, duration > 0, video == nil else { return nil }
    return min(max(0, duration - 0.15), max(0, min(1, fraction)) * duration)
  }
  var key: String { id.rawValue + "·" + name + "·" + artist + "·" + (videoID ?? "") }
  func elapsed(_ now: Date) -> Double {
    max(0, min(duration, seconds + (playing ? max(0, now.timeIntervalSince(time)) : 0)))
  }
}

private typealias AE = NSAppleEventDescriptor
private func code(_ text: String) -> UInt32 { text.utf8.reduce(0) { ($0 << 8) | UInt32($1) } }
// Send only the documented player properties and transport commands to a running player.
private struct PlayerSession {
  let source: Player
  let pid: pid_t
  private func request(_ group: String, _ verb: String, _ param: AE? = nil, value: AE? = nil) throws
    -> AE?
  {
    let event = AE(
      eventClass: code(group), eventID: code(verb), targetDescriptor: AE(processIdentifier: pid),
      returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID)
    )
    if let param { event.setParam(param, forKeyword: keyDirectObject) }
    if let value { event.setParam(value, forKeyword: code("data")) }
    let answer = try event.sendEvent(options: [.waitForReply, .neverInteract], timeout: 1.6)
    if let number = answer.paramDescriptor(forKeyword: keyErrorNumber)?.int32Value, number != 0 {
      throw NSError(domain: NSOSStatusErrorDomain, code: Int(number))
    }
    return answer.paramDescriptor(forKeyword: keyDirectObject)
  }
  func command(_ action: Transport) throws {
    _ = try request(source == .spotify ? "spfy" : "hook", action.rawValue)
  }
  func seek(_ seconds: Double, track: Song) throws {
    // Re-check the current track on the player queue before writing a position.
    let current = spec("pTrk")
    guard try request("core", "getd", spec("pnam", of: current))?.stringValue == track.name,
      track.artist.isEmpty
        || (try? request("core", "getd", spec("pArt", of: current)))?.stringValue == track.artist
    else { throw CocoaError(.userCancelled) }
    _ = try request("core", "setd", spec("pPos"), value: AE(double: seconds))
  }
  private func spec(_ property: String, of container: AE? = nil) -> AE {
    let item = AE.record()
    let index = property == "cArt"
    item.setDescriptor(AE(typeCode: code(index ? property : "prop")), forKeyword: code("want"))
    item.setDescriptor(AE(enumCode: code(index ? "indx" : "prop")), forKeyword: code("form"))
    item.setDescriptor(
      index ? AE(int32: 1) : AE(typeCode: code(property)), forKeyword: code("seld"))
    item.setDescriptor(container ?? AE.null(), forKeyword: code("from"))
    return item.coerce(toDescriptorType: typeObjectSpecifier) ?? item
  }
  func read(previous: Song?) throws -> Song? {
    let target = AE(bundleIdentifier: source.rawValue)
    let permit = AEDeterminePermissionToAutomateTarget(
      target.aeDesc, typeWildCard, typeWildCard, true)
    if permit != noErr { throw NSError(domain: NSOSStatusErrorDomain, code: Int(permit)) }
    guard let state = try request("core", "getd", spec("pPlS"))?.enumCodeValue,
      state == code("kPSP") || state == code("kPSp")
    else { return nil }
    let track = spec("pTrk")
    func property(_ name: String, _ parent: AE?) -> AE? {
      try? request("core", "getd", spec(name, of: parent))
    }
    guard let title = property("pnam", track)?.stringValue, !title.isEmpty else { return nil }
    let artist = property("pArt", track)?.stringValue ?? ""
    let position = property("pPos", nil)?.doubleValue ?? 0
    let duration = (property("pDur", track)?.doubleValue ?? 0) / (source == .spotify ? 1000 : 1)
    var song = Song(
      id: source, name: title, artist: artist, playing: state == code("kPSP"), seconds: position,
      duration: duration)
    if let previous, previous.key == song.key, previous.art != nil || previous.url != nil {
      song.art = previous.art
      song.url = previous.url
    } else if source == .spotify {
      if let s = property("aUrl", track)?.stringValue, let url = URL(string: s),
        url.scheme == "https",
        let host = url.host,
        host == "i.scdn.co" || host.hasSuffix(".spotifycdn.com") || host.hasSuffix(".scdn.co")
      {
        song.url = url
      }
    } else if let bytes = property("pRaw", spec("cArt", of: track))?.data {
      song.art = cover(bytes)
    }
    return song
  }
}
// Chrome's scripting dictionary exposes tab titles and URLs, but no playback state.
// Do not run page scripts. Only inspect titles of matching videos in normal windows.
struct YouTubeVideo: Equatable {
  let id: String
  let window: Int
  let tab: Int

  static func videoID(_ raw: String) -> String? {
    guard let url = URLComponents(string: raw), url.scheme == "https",
      let host = url.host?.lowercased(),
      ["youtube.com", "www.youtube.com", "music.youtube.com", "m.youtube.com"].contains(host)
    else { return nil }
    let path = url.path.split(separator: "/")
    var id: String?
    if path == ["watch"] {
      id = url.queryItems?.first { $0.name == "v" }?.value
    } else if path.count == 2 && ["shorts", "live", "embed"].contains(path[0]) {
      id = String(path[1])
    }
    guard let id, id.utf8.count == 11,
      id.range(of: "^[a-zA-Z0-9_-]{11}$", options: .regularExpression) != nil
    else { return nil }
    return id
  }
  func song(_ title: String) -> Song {
    let name = title.replacingOccurrences(
      of: " - YouTube( Music)?$", with: "", options: .regularExpression
    )
    .replacingOccurrences(of: #"^\(\d+\)\s+"#, with: "", options: .regularExpression)
    return Song(
      id: .youtube, name: name.isEmpty ? "YouTube" : String(name.prefix(280)),
      artist: "YouTube · Chrome", playing: false, seconds: 0, duration: 0,
      url: URL(string: "https://i.ytimg.com/vi/\(id)/mqdefault.jpg"), video: self)
  }
}

extension PlayerSession {
  fileprivate func elements(_ kind: String, _ index: Int?, _ parent: AE? = nil) -> AE {
    let item = AE.record()
    item.setDescriptor(AE(typeCode: code(kind)), forKeyword: code("want"))
    item.setDescriptor(AE(enumCode: code("indx")), forKeyword: code("form"))
    var all = UInt32(kAEAll)
    let which =
      index.map { AE(int32: Int32($0)) } ?? AE(
        descriptorType: typeAbsoluteOrdinal, bytes: &all, length: 4)!
    item.setDescriptor(which, forKeyword: code("seld"))
    item.setDescriptor(parent ?? AE.null(), forKeyword: code("from"))
    return item.coerce(toDescriptorType: typeObjectSpecifier) ?? item
  }
  fileprivate func values(_ name: String, _ obj: AE) throws -> [String] {
    guard let list = try request("core", "getd", spec(name, of: obj)) else { return [] }
    if list.descriptorType != typeAEList { return [list.stringValue ?? ""] }
    return (0..<list.numberOfItems).map { list.atIndex($0 + 1)?.stringValue ?? "" }
  }
  fileprivate func chromeSong(previous: YouTubeVideo?) throws -> Song? {
    let target = AE(bundleIdentifier: source.rawValue)
    let permit = AEDeterminePermissionToAutomateTarget(
      target.aeDesc, typeWildCard, typeWildCard, true)
    guard permit == noErr else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(permit)) }
    let modes = try values("mode", elements("cwin", nil))
    var choice: YouTubeVideo?
    for (i, mode) in modes.enumerated() where mode == "normal" {
      let window = elements("cwin", i + 1)
      let urls = try values("URL ", elements("CrTb", nil, window))
      let matches = urls.enumerated().compactMap { j, url in
        YouTubeVideo.videoID(url).map { YouTubeVideo(id: $0, window: i + 1, tab: j + 1) }
      }
      guard let first = matches.first else { continue }
      let active = try request("core", "getd", spec("acTI", of: window))?.int32Value ?? 0
      if let front = matches.first(where: { $0.tab == Int(active) }) {
        choice = front
        break
      }
      if choice == nil || matches.contains(where: { $0.id == previous?.id }) {
        choice = matches.first { $0.id == previous?.id } ?? first
      }
    }
    guard let choice else { return nil }
    let window = elements("cwin", choice.window)
    let tab = elements("CrTb", choice.tab, window)
    guard try values("mode", window).first == "normal",
      let title = try values("pnam", tab).first, let raw = try values("URL ", tab).first,
      YouTubeVideo.videoID(raw) == choice.id
    else { return nil }
    return choice.song(title)
  }
  fileprivate func focus(_ video: YouTubeVideo) throws {
    let window = elements("cwin", video.window)
    let tab = elements("CrTb", video.tab, window)
    guard try values("mode", window).first == "normal",
      let raw = try values("URL ", tab).first, YouTubeVideo.videoID(raw) == video.id
    else { return }
    for (property, value) in [("acTI", video.tab), ("pidx", 1)] {
      _ = try request("core", "setd", spec(property, of: window), value: AE(int32: Int32(value)))
    }
    DispatchQueue.main.async { NSRunningApplication(processIdentifier: pid)?.activate() }
  }
}

private func cover(_ bytes: Data) -> NSImage? {
  guard bytes.count < 12_000_000, let image = CGImageSourceCreateWithData(bytes as CFData, nil),
    let small = CGImageSourceCreateThumbnailAtIndex(
      image, 0,
      [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceThumbnailMaxPixelSize: 340, kCGImageSourceShouldCacheImmediately: true,
      ] as CFDictionary)
  else { return nil }
  return NSImage(cgImage: small, size: .zero)
}

final class Media: ObservableObject {
  @Published var songs = [Song]()
  @Published var folded = false
  @Published var denied = false
  @Published var chromeDenied = false
  @Published var chromeFailed = false
  private var browserBusy = false
  private var chromeBusy = false
  private var extensionActive = false
  private let tabQueue = DispatchQueue(label: "local.buds6proformac.tabs", qos: .utility)
  @Published var authorizing = false
  @Published var trouble = false
  var playing: Bool { songs.contains { $0.playing } }
  // The audio device can remain open long after an app pauses. Prefer the
  // player's state, and only consult Chrome activity for a title-only tab.
  func showsWaves(outputRunning: Bool, chromeRunning: Bool) -> Bool {
    if playing { return true }
    if songs.contains(where: { $0.video != nil }) { return chromeRunning }
    return songs.isEmpty && outputRunning && hints.isEmpty
  }

  private struct Hint {
    let id = UUID()
    let playing: Bool
    let previous: Bool
  }
  private var hints: [Player: Hint] = [:]
  private var readAgain = false
  private var browserAgain = false

  private func updatePlayback(_ player: Player, playing: Bool) {
    guard let index = songs.firstIndex(where: { $0.id == player && $0.video == nil }),
      songs[index].playing != playing
    else { return }
    var track = songs[index]
    let now = Date()
    track.seconds = track.elapsed(now)
    track.time = now
    track.playing = playing
    songs[index] = track
  }

  // Protect against an older in-flight metadata request reporting "playing"
  // again while the pause command is being delivered.
  @discardableResult
  func anticipateToggle(_ player: Player) -> UUID? {
    guard let track = songs.first(where: { $0.id == player && $0.video == nil }) else { return nil }
    let hint = Hint(playing: !track.playing, previous: track.playing)
    hints[player] = hint
    updatePlayback(player, playing: hint.playing)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in
      guard let self, self.hints[player]?.id == hint.id else { return }
      self.hints[player] = nil
      self.refresh()
    }
    return hint.id
  }
  func commandFailed(_ player: Player, token: UUID?) {
    if let token, let hint = hints[player], hint.id == token {
      hints[player] = nil
      updatePlayback(player, playing: hint.previous)
    }
    trouble = true
  }

  func receivePlayback(_ player: Player, info: [AnyHashable: Any]?) {
    let value =
      (info?["Player State"] ?? info?["PlayerState"] ?? info?["Playback State"]) as? String
    let playing: Bool?
    switch value?.lowercased() {
    case "paused", "stopped": playing = false
    case "playing": playing = true
    default: playing = nil
    }
    if let playing {
      hints[player] = nil
      updatePlayback(player, playing: playing)
    }
    if visible { refresh() }
  }

  private let queue = DispatchQueue(label: "local.buds6proformac.players", qos: .userInitiated)
  private var visible = false, busy = false
  private var timer: Timer?
  private var listeners = [NSObjectProtocol]()
  private let browserQueue = DispatchQueue(label: "local.buds6proformac.browser", qos: .utility)
  private var covers = [URL: URLSessionDataTask]()
  private var lastFailed = [URL: Date]()
  private let cache = NSCache<NSURL, NSImage>()
  private let network: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.httpShouldSetCookies = false
    config.timeoutIntervalForRequest = 7
    config.urlCache = nil
    return URLSession(configuration: config)
  }()
  func start() {
    guard !visible else { return }
    visible = true
    cache.countLimit = 8
    refresh()
    let center = DistributedNotificationCenter.default()
    for note in [
      "local.buds6proformac.youtube.updated", "com.spotify.client.PlaybackStateChanged",
      "com.apple.Music.playerInfo",
    ] {
      listeners.append(
        center.addObserver(forName: .init(note), object: nil, queue: .main) { [weak self] event in
          guard let self, self.visible else { return }
          switch note {
          case "com.spotify.client.PlaybackStateChanged":
            self.receivePlayback(.spotify, info: event.userInfo)
          case "com.apple.Music.playerInfo":
            self.receivePlayback(.music, info: event.userInfo)
          default: self.readBrowser()
          }
        })
    }
    timer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
      self?.refresh()
    }
    timer?.tolerance = 0.4
  }
  func stop() {
    visible = false
    hints.removeAll()
    pendingSeeks.removeAll()
    readAgain = false
    browserAgain = false
    timer?.invalidate()
    timer = nil
    for item in listeners { DistributedNotificationCenter.default().removeObserver(item) }
    listeners = []
    for task in covers.values { task.cancel() }
    covers.removeAll()
  }
  private func session(_ player: Player) -> PlayerSession? {
    guard
      let instance = NSRunningApplication.runningApplications(withBundleIdentifier: player.rawValue)
        .first
    else { return nil }
    return PlayerSession(source: player, pid: instance.processIdentifier)
  }
  private var pendingSeeks = [Player: UUID]()
  // Keep the UI at the released position while a previously queued read finishes.
  func seek(_ track: Song, to seconds: Double) {
    guard seconds.isFinite, let index = songs.firstIndex(where: { $0.key == track.key }),
      let position = songs[index].position(at: seconds / songs[index].duration)
    else { return }
    let source = track.id
    let player = source == .youtube ? nil : session(source)
    guard player != nil || (source == .youtube && track.videoID != nil) else {
      trouble = true
      refresh()
      return
    }
    let token = UUID()
    pendingSeeks[source] = token
    let previous = songs[index]
    var revised = previous
    revised.time = Date()
    revised.seconds = position
    songs[index] = revised
    let work = source == .youtube ? browserQueue : queue
    work.async {
      let success: Bool
      if let player {
        do {
          try player.seek(position, track: track)
          success = true
        } catch { success = false }
      } else if let videoID = track.videoID,
        let payload = try? JSONSerialization.data(withJSONObject: [
          "id": videoID, "seconds": position,
        ])
      {
        success = self.exchange(5, payload) == Data([1])
      } else {
        success = false
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + (success ? 0.18 : 0)) {
        guard self.pendingSeeks[source] == token else { return }
        self.pendingSeeks[source] = nil
        if !success, let i = self.songs.firstIndex(where: { $0.key == previous.key }) {
          var restored = self.songs[i]
          restored.time = Date()
          restored.seconds = previous.elapsed(restored.time)
          self.songs[i] = restored
          self.trouble = true
        }
        self.refresh()
      }
    }
  }
  func control(_ source: Player, _ command: Transport) {
    if source == .youtube {
      browserCommand(command, token: command == .play ? anticipateToggle(source) : nil)
      return
    }
    guard let session = session(source) else {
      refresh()
      return
    }
    let token = command == .play ? anticipateToggle(source) : nil
    queue.async {
      do { try session.command(command) } catch {
        DispatchQueue.main.async { self.commandFailed(source, token: token) }
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + (command == .play ? 0.06 : 0.2)) {
        self.refresh()
      }
    }
  }
  func showVideo(_ video: YouTubeVideo) {
    guard let chrome = session(.youtube) else { return }
    tabQueue.async {
      do { try chrome.focus(video) } catch { DispatchQueue.main.async { self.trouble = true } }
      DispatchQueue.main.async { self.refresh() }
    }
  }
  private func readBrowser() {
    guard !browserBusy else {
      browserAgain = true
      return
    }
    browserBusy = true
    browserQueue.async {
      let list = self.browserTracks()
      DispatchQueue.main.async {
        self.browserBusy = false
        guard self.visible else { return }
        if self.browserAgain {
          self.browserAgain = false
          self.readBrowser()
          return
        }
        self.extensionActive = !list.isEmpty
        guard list.isEmpty, let chrome = self.session(.youtube) else {
          self.setBrowser(list)
          return
        }
        guard !self.chromeBusy else { return }
        self.chromeBusy = true
        let previous = self.songs.first(where: { $0.id == .youtube })?.video
        self.tabQueue.async {
          let result = Result { try chrome.chromeSong(previous: previous) }
          DispatchQueue.main.async {
            self.chromeBusy = false
            guard self.visible, !self.extensionActive else { return }
            switch result {
            case .success(let song): self.setBrowser(song.map { [$0] } ?? [])
            case .failure(let error):
              let blocked = [-1743, -1744].contains((error as NSError).code)
              self.setBrowser([], denied: blocked, failed: !blocked)
            }
          }
        }
      }
    }
  }
  private func setBrowser(_ list: [Song], denied: Bool = false, failed: Bool = false) {
    if chromeDenied != denied { chromeDenied = denied }
    if chromeFailed != failed { chromeFailed = failed }
    apply(songs.filter { $0.id != .youtube } + list)
  }
  func refresh() {
    guard visible else { return }
    readBrowser()
    guard !busy else {
      readAgain = true
      return
    }
    busy = true
    let sessions = [Player.music, .spotify].compactMap { session($0) }
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.25) { [weak self] in
      if let self, self.busy, self.visible, !sessions.isEmpty, self.songs.isEmpty {
        self.authorizing = true
      }
    }
    let before = songs
    queue.async {
      var results = [Song]()
      var permission = false
      for player in sessions {
        do {
          let old = before.first { $0.id == player.source }
          if let song = try player.read(previous: old) { results.append(song) }
        } catch {
          if [-1743, -1744].contains((error as NSError).code) { permission = true }
        }
      }
      let snapshot = results
      let blocked = permission
      DispatchQueue.main.async {
        self.busy = false
        if self.authorizing { self.authorizing = false }
        guard self.visible else { return }
        if self.readAgain {
          self.readAgain = false
          self.refresh()
          return
        }
        if self.denied != blocked { self.denied = blocked }
        self.apply(snapshot + self.songs.filter { $0.id == .youtube })
      }
    }
  }
  private func apply(_ tracks: [Song]) {
    var list = tracks
    for i in list.indices {
      if pendingSeeks[list[i].id] != nil,
        let local = songs.first(where: { $0.key == list[i].key })
      {
        list[i].seconds = local.elapsed(Date())
        list[i].time = Date()
      }
      if let hint = hints[list[i].id], list[i].video == nil,
        list[i].playing != hint.playing
      {
        list[i].playing = hint.playing
      }
      if let url = list[i].url {
        if let art = cache.object(forKey: url as NSURL) {
          list[i].art = art
        } else if covers[url] == nil
          && Date().timeIntervalSince(lastFailed[url] ?? .distantPast) > 25
        {
          fetch(url)
        }
      }
    }
    let previous = songs.map { $0.id }
    list.sort { a, b in
      if a.playing != b.playing { return a.playing }
      return (previous.firstIndex(of: a.id) ?? 20) < (previous.firstIndex(of: b.id) ?? 20)
    }
    if list.count != songs.count
      || zip(list, songs).contains(where: { a, b in
        a.key != b.key || a.video != b.video || a.playing != b.playing
          || abs(a.duration - b.duration) > 0.5
          || abs(a.seconds - b.elapsed(a.time)) > 1.3 || a.art !== b.art || a.url != b.url
      })
    {
      songs = list
    }
  }
  private func fetch(_ url: URL) {
    let task = network.dataTask(with: url) { [weak self] data, _, error in
      let image = data.flatMap(cover)
      DispatchQueue.main.async {
        guard let self, (error as? URLError)?.code != .cancelled else { return }
        self.covers[url] = nil
        if let image {
          self.cache.setObject(image, forKey: url as NSURL)
          if let i = self.songs.firstIndex(where: { $0.url == url }) { self.songs[i].art = image }
        } else {
          self.lastFailed[url] = Date()
        }
      }
    }
    covers[url] = task
    task.resume()
  }
  private struct YouTube: Decodable {
    let id, title, artist: String
    let playing: Bool
    let time, duration, position: Double
  }
  private func exchange(_ action: Int32, _ payload: Data? = nil) -> Data? {
    guard let port = CFMessagePortCreateRemote(nil, "local.buds6proformac.youtube" as CFString)
    else { return nil }
    var response: Unmanaged<CFData>?
    let result = CFMessagePortSendRequest(
      port, action, payload as CFData?, 0.14, 0.18, CFRunLoopMode.defaultMode.rawValue, &response)
    guard result == kCFMessagePortSuccess else { return nil }
    return response?.takeRetainedValue() as Data?
  }
  private func browserTracks() -> [Song] {
    guard let bytes = exchange(1), bytes.count <= 8192,
      let item = try? JSONDecoder().decode(YouTube.self, from: bytes),
      item.id.range(of: "^[a-zA-Z0-9_-]{11}$", options: .regularExpression) != nil,
      !item.title.isEmpty
    else { return [] }
    let start = Date(timeIntervalSince1970: item.time / 1000)
    let elapsed = item.position + (item.playing ? max(0, Date().timeIntervalSince(start)) : 0)
    return [
      Song(
        id: .youtube, name: item.title, artist: item.artist, playing: item.playing,
        seconds: elapsed, duration: item.duration,
        url: URL(string: "https://i.ytimg.com/vi/\(item.id)/mqdefault.jpg"), videoID: item.id)
    ]
  }
  private func browserCommand(_ command: Transport, token: UUID?) {
    browserQueue.async {
      let id: Int32 = command == .back ? 2 : command == .play ? 3 : 4
      if self.exchange(id) == nil {
        DispatchQueue.main.async { self.commandFailed(.youtube, token: token) }
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) {
        if self.visible { self.readBrowser() }
      }
    }
  }
}
