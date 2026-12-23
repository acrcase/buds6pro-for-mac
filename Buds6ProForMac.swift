import AppKit
import Carbon.HIToolbox
import Combine
import ServiceManagement
import SwiftUI

@main
final class Buds6ProForMac: NSObject, NSApplicationDelegate, NSPopoverDelegate {
  static let owner = Buds6ProForMac()
  static func main() {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    app.delegate = owner
    app.run()
  }
  let buds = Buds()
  let volume = Volume()
  let media = Media()
  let pop = NSPopover()
  private var item: NSStatusItem!
  private var globalClicks: Any?
  private var localClicks: Any?
  private var focusObserver: NSObjectProtocol?
  private var panelID = UUID()
  private var pendingHeight: CGFloat?
  private var observer: AnyCancellable?
  private var percent: Bool {
    get { UserDefaults.standard.bool(forKey: "showPercent") }
    set { UserDefaults.standard.set(newValue, forKey: "showPercent") }
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    guard let b = item.button else { return }
    b.image = NSImage(
      systemSymbolName: "earbuds", accessibilityDescription: "buds6pro for mac • Redmi Buds 6 Pro")
    b.imagePosition = .imageLeading
    b.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    b.target = self
    b.action = #selector(toggle)
    b.sendAction(on: [.leftMouseUp, .rightMouseUp])
    pop.behavior = .transient
    pop.animates = true
    pop.delegate = self
    observer = buds.objectWillChange.receive(on: RunLoop.main).sink { [weak self] in self?.update()
    }
    buds.start()
    let event = NSAppleEventManager.shared().currentAppleEvent
    let fromLogin =
      event?.eventID == kAEOpenApplication
      && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue
        == keyAELaunchedAsLogInItem
    if CommandLine.arguments.contains("--enable-login"),
      SMAppService.mainApp.status == .notRegistered
    {
      changeLogin()
    }
    if !fromLogin && !CommandLine.arguments.contains("--background") {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
        if !self.pop.isShown { self.showPanel() }
      }
    }
    update()
    if CommandLine.arguments.contains("--check-login") {
      NSLog("Login registration status %d", SMAppService.mainApp.status.rawValue)
    }
  }
  func update() {
    let lowest = buds.cells.prefix(2).compactMap { $0?.percent }.min() ?? buds.systemLevel
    item.button?.title = percent ? (lowest.map { " %\($0)" } ?? "") : ""
    var lines = ["Redmi Buds 6 Pro"]
    if let mode = buds.mode { lines.append(mode.title) }
    for (i, cell) in buds.cells.enumerated() {
      if let cell { lines.append(["Sol", "Sağ", "Kutu"][i] + " %\(cell.percent)") }
    }
    if !buds.connected { lines.append("Bağlı değil") }
    item.button?.toolTip = lines.joined(separator: "\n")
  }
  @objc func toggle() {
    if NSApp.currentEvent?.type == .rightMouseUp {
      closePanel()
      options()
      return
    }
    if pop.isShown {
      pop.performClose(nil)
      return
    }
    showPanel()
  }
  func showPanel() {
    guard let b = item?.button, !pop.isShown else { return }
    buds.visible = true
    buds.refresh()
    volume.update()
    media.start()
    let id = UUID()
    panelID = id
    pendingHeight = nil
    let limit = (b.window?.screen?.visibleFrame.height ?? 800) - 46
    let view = Panel(
      buds: buds, volume: volume, media: media, options: { [weak self] in self?.options() },
      resize: { [weak self] height in self?.scheduleResize(height, for: id) },
      heightLimit: limit)
    let host = NSHostingController(rootView: view)
    host.sizingOptions = []
    pop.contentViewController = host
    pop.contentSize = NSSize(
      width: 366,
      height: min(media.folded ? 481 : 534, limit))
    NSApp.activate()
    pop.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
    pop.contentViewController?.view.window?.makeKey()
    watchOutsideClicks()
  }
  private func scheduleResize(_ height: CGFloat, for id: UUID) {
    guard panelID == id else { return }
    let scheduled = pendingHeight != nil
    pendingHeight = height
    guard !scheduled else { return }
    DispatchQueue.main.async { [weak self] in
      guard let self, self.panelID == id, let height = self.pendingHeight else { return }
      self.pendingHeight = nil
      guard self.pop.isShown, abs(self.pop.contentSize.height - height) >= 0.5 else { return }
      // Apply only the newest measurement, in one non-animated AppKit layout.
      let wasAnimated = self.pop.animates
      self.pop.animates = false
      NSAnimationContext.runAnimationGroup { context in
        context.duration = 0
        context.allowsImplicitAnimation = false
        self.pop.contentSize = NSSize(width: 366, height: height)
        self.pop.contentViewController?.view.window?.contentView?.layoutSubtreeIfNeeded()
      }
      self.pop.animates = wasAnimated
    }
  }
  func popoverDidShow(_ notification: Notification) {
    if globalClicks == nil { watchOutsideClicks() }
    pop.contentViewController?.view.window?.makeKey()
    if CommandLine.arguments.contains("--check-panel") {
      NSLog(
        "Panel shown, active %d, global %d, local %d", NSApp.isActive ? 1 : 0,
        globalClicks != nil ? 1 : 0, localClicks != nil ? 1 : 0)
    }
  }
  func applicationDidResignActive(_ notification: Notification) {
    closePanel()
  }
  // A menu-bar app may never become the active application, so resignActive
  // alone misses clicks in the already active Finder or browser window.
  private func watchOutsideClicks() {
    removeClickObservers()
    let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    globalClicks = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in
      self?.closePanel()
    }
    localClicks = NSEvent.addLocalMonitorForEvents(matching: [clicks, .keyDown]) {
      [weak self] event in
      guard let self, self.pop.isShown else { return event }
      if event.type == .keyDown {
        if event.keyCode == 53 {
          self.closePanel()
          return nil
        }
        return event
      }
      if let window = event.window {
        if window === self.item.button?.window { return event }
        if let panel = self.pop.contentViewController?.view.window,
          window === panel || window.parent === panel || window.sheetParent === panel
        {
          return event
        }
      }
      self.closePanel()
      return event
    }
    focusObserver = NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
    ) { [weak self] note in
      guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
        app.processIdentifier != ProcessInfo.processInfo.processIdentifier
      else { return }
      self?.closePanel()
    }
  }
  private func removeClickObservers() {
    if let globalClicks { NSEvent.removeMonitor(globalClicks) }
    if let localClicks { NSEvent.removeMonitor(localClicks) }
    if let focusObserver { NSWorkspace.shared.notificationCenter.removeObserver(focusObserver) }
    globalClicks = nil
    localClicks = nil
    focusObserver = nil
  }
  private func closePanel() {
    guard pop.isShown else { return }
    removeClickObservers()
    pop.close()
  }
  func popoverDidClose(_ notification: Notification) {
    if CommandLine.arguments.contains("--check-panel") { NSLog("Panel closed") }
    removeClickObservers()
    panelID = UUID()
    pendingHeight = nil
    buds.visible = false
    media.stop()
    volume.stopObserving()
    pop.contentViewController = nil
  }
  func options() {
    let menu = NSMenu()
    let status = SMAppService.mainApp.status
    let login = menu.addItem(
      withTitle: "Girişte aç", action: #selector(changeLogin), keyEquivalent: "")
    login.state = status == .enabled ? .on : status == .requiresApproval ? .mixed : .off
    login.toolTip = "Mac’e giriş yaptığında menü çubuğunda otomatik olarak başlatır."
    if status == .requiresApproval {
      menu.addItem(
        withTitle: "Giriş öğelerine izin ver…", action: #selector(loginSettings), keyEquivalent: "")
    }
    let mark = menu.addItem(
      withTitle: "Menü çubuğunda pil yüzdesi", action: #selector(changePercent), keyEquivalent: "")
    mark.state = percent ? .on : .off
    mark.toolTip = "İki kulaklıktan şarjı daha az olanı gösterir."
    menu.addItem(
      withTitle: "YouTube eklentisini hazırla…", action: #selector(setupYouTube), keyEquivalent: "")
    menu.addItem(withTitle: "Bluetooth ayarları…", action: #selector(bluetooth), keyEquivalent: "")
    menu.addItem(.separator())
    menu.addItem(withTitle: "buds6pro for mac’ten çık", action: #selector(quit), keyEquivalent: "q")
    for entry in menu.items { entry.target = self }
    menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
  }
  @objc func setupYouTube() {
    let fm = FileManager.default
    let name = "local.buds6proformac.youtube"
    let root = fm.homeDirectoryForCurrentUser
    let destination = root.appendingPathComponent(
      "Library/Application Support/Google/Chrome/NativeMessagingHosts")
    let folder = Bundle.main.resourceURL!.appendingPathComponent("YouTube")
    let alert = NSAlert()
    do {
      let manifest: [String: Any] = [
        "name": name, "description": "buds6pro for mac · YouTube",
        "path": Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/BudsYouTube").path,
        "type": "stdio",
        "allowed_origins": ["chrome-extension://nckehhminbenmbadigkphpegadfcbphf/"],
      ]
      try fm.createDirectory(at: destination, withIntermediateDirectories: true)
      try JSONSerialization.data(withJSONObject: manifest, options: .prettyPrinted).write(
        to: destination.appendingPathComponent(name + ".json"), options: .atomic)

      alert.messageText = "YouTube bağlantısı hazır"
      alert.informativeText =
        "Chrome’da chrome://extensions sayfasını aç. Geliştirici modunu açıp Paketlenmemiş öğe yükle düğmesine tıkla. Klasör seçiminde ⌘⇧G ile panoya kopyaladığın yolu yapıştır ve YouTube sekmelerini yenile."
    } catch {
      alert.messageText = "YouTube bağlantısı hazırlanamadı"
      alert.informativeText = error.localizedDescription
    }
    if alert.messageText == "YouTube bağlantısı hazır" {
      alert.addButton(withTitle: "Klasör yolunu kopyala")
      alert.addButton(withTitle: "Kapat")
      if alert.runModal() == .alertFirstButtonReturn {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(folder.path, forType: .string)
      }
    } else {
      alert.runModal()
    }
  }
  @objc func loginSettings() { SMAppService.openSystemSettingsLoginItems() }

  @objc func changeLogin() {
    let service = SMAppService.mainApp
    do {
      switch service.status {
      case .enabled, .requiresApproval: try service.unregister()
      default:
        try service.register()
        if service.status == .requiresApproval { loginSettings() }
      }
    } catch {
      let alert = NSAlert()
      alert.messageText = "Girişte aç ayarı değiştirilemedi"
      alert.informativeText = error.localizedDescription
      alert.addButton(withTitle: "Giriş öğelerini aç")
      alert.addButton(withTitle: "Kapat")
      if alert.runModal() == .alertFirstButtonReturn { loginSettings() }
    }
  }
  @objc func changePercent() {
    percent.toggle()
    update()
  }
  @objc func bluetooth() {
    pop.close()
    settings()
  }
  @objc func quit() { NSApp.terminate(nil) }
  func applicationWillTerminate(_ notification: Notification) { buds.stop() }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    showPanel()
    return true
  }
}
