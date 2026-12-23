import AppKit
import SwiftUI

private struct TimeStrip: View {
  let song: Song
  let seek: (Song, Double) -> Void
  @GestureState private var preview: Double?
  @State private var hovering = false
  @Environment(\.accessibilityReduceMotion) private var reduced
  private func time(_ t: Double) -> String {
    let value = Int(min(359999, max(0, t)))
    if value >= 3600 {
      return String(format: "%d:%02d:%02d", value / 3600, value / 60 % 60, value % 60)
    }
    return String(format: "%d:%02d", value / 60, value % 60)
  }
  var body: some View {
    TimelineView(.periodic(from: .now, by: song.playing ? 1 : 86400)) { context in
      let elapsed = preview ?? song.elapsed(context.date)
      let tracking = hovering || preview != nil
      HStack(spacing: 9) {
        // Reserve a fixed timestamp width so dragging across 9:59 cannot move the track.
        Text(time(song.duration)).hidden().overlay(alignment: .trailing) {
          Text(time(elapsed)).foregroundStyle(.white.opacity(preview == nil ? 0.86 : 1))
        }.fixedSize()
        GeometryReader { g in
          let width = max(1, g.size.width)
          let x = width * CGFloat(min(1, max(0, elapsed / song.duration)))
          let thickness: CGFloat = tracking ? 5 : 3.5
          ZStack(alignment: .leading) {
            Capsule().fill(.white.opacity(0.26)).frame(height: thickness)
            Capsule().fill(.white.opacity(0.95)).frame(width: x, height: thickness)
            Circle().fill(.white).frame(width: 10, height: 10)
              .shadow(color: .black.opacity(0.32), radius: 2, y: 1)
              .scaleEffect(preview != nil ? 1.08 : tracking ? 0.96 : 0.55)
              .opacity(tracking ? 1 : 0).offset(x: x - 5)
          }
          .frame(width: width, height: g.size.height, alignment: .leading)
          .animation(reduced ? nil : .easeOut(duration: 0.13), value: tracking)
          .contentShape(Rectangle())
          .onHover { hovering = $0 }
          .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .local)
              .updating($preview) { gesture, state, transaction in
                transaction.disablesAnimations = true
                state = song.position(at: Double(gesture.location.x / width))
              }
              .onEnded { gesture in
                if let position = song.position(at: Double(gesture.location.x / width)) {
                  seek(song, position)
                }
              })
        }.frame(height: 22)
        Text(time(song.duration)).fixedSize()
      }
      .monospacedDigit().font(.system(size: 10, weight: .medium))
      .foregroundStyle(.white.opacity(0.85))
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("Oynatma konumu")
      .accessibilityValue("\(time(elapsed)) / \(time(song.duration))")
      .accessibilityAdjustableAction { direction in
        switch direction {
        case .increment: seek(song, elapsed + 5)
        case .decrement: seek(song, elapsed - 5)
        @unknown default: break
        }
      }
    }
  }
}
private struct PlayingRow: View {
  let song: Song
  let seek: (Song, Double) -> Void
  let showVideo: (YouTubeVideo) -> Void
  let transport: (Player, Transport) -> Void
  @State private var highlight: Transport?
  @Environment(\.accessibilityReduceMotion) var reduce
  // The title often arrives before its artwork. Keep the last bitmap in place
  // while the next cover loads. A newer track cancels the pending fallback.
  @State private var retainedArt: NSImage?
  private struct ArtworkRequest: Hashable {
    let track: String
    let image: ObjectIdentifier?
  }
  private var request: ArtworkRequest {
    ArtworkRequest(track: song.key, image: song.art.map(ObjectIdentifier.init))
  }
  private var artwork: NSImage? { song.art ?? retainedArt }
  private var dissolve: Animation? {
    reduce ? nil : .timingCurve(0.25, 0.08, 0.2, 1, duration: 0.42)
  }
  private var art: some View {
    ZStack {
      Group {
        if let artwork {
          Image(nsImage: artwork).resizable().interpolation(.high).scaledToFill()
        } else {
          LinearGradient(
            colors: [.indigo, .teal], startPoint: .topLeading, endPoint: .bottomTrailing
          )
          .overlay(Image(systemName: "music.note").font(.title2))
        }
      }
      .id(artwork.map(ObjectIdentifier.init))
      .transition(.opacity)
    }
    .animation(dissolve, value: artwork.map(ObjectIdentifier.init))
    .allowsHitTesting(false)
  }
  private var caption: some View {
    ZStack(alignment: .leading) {
      VStack(alignment: .leading, spacing: 4) {
        Text(song.name).font(.system(size: 13.5, weight: .semibold))
        Text(song.artist.isEmpty ? song.id.label : song.artist)
          .font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.77))
      }
      .lineLimit(1)
      .frame(maxWidth: .infinity, alignment: .leading)
      .id(song.key)
      .transition(
        .asymmetric(
          insertion: .opacity.combined(with: .offset(y: 3)),
          removal: .opacity.combined(with: .offset(y: -3))))
    }
    .animation(reduce ? nil : .easeInOut(duration: 0.27), value: song.key)
    .help(song.name + " · " + song.artist)
  }
  private func button(_ key: Transport, _ image: String, _ label: String) -> some View {
    let main = key == .play
    return Button {
      transport(song.id, key)
    } label: {
      Image(systemName: image)
        .font(.system(size: main ? 15 : 14, weight: .bold))
        .contentTransition(.symbolEffect(.replace))
        .frame(width: main ? 32 : 25, height: 32)
        .foregroundStyle(main ? Color.black.opacity(0.82) : Color.white)
        .background(Circle().fill(.white.opacity(main ? 0.97 : highlight == key ? 0.17 : 0)))
        .scaleEffect(!reduce && highlight == key ? 1.08 : 1)
        .animation(reduce ? nil : .easeOut(duration: 0.15), value: highlight)
        .contentShape(Rectangle())
    }.buttonStyle(.plain).onHover { highlight = $0 ? key : nil }.help(label).accessibilityLabel(
      label)
  }
  var body: some View {
    VStack(spacing: 5) {
      HStack(spacing: 11) {
        art.frame(width: 49, height: 49).clipShape(RoundedRectangle(cornerRadius: 10))
          .overlay(RoundedRectangle(cornerRadius: 10).stroke(.white.opacity(0.18), lineWidth: 0.6))
          .shadow(color: .black.opacity(0.22), radius: 4, y: 2)
          .overlay(alignment: .bottomTrailing) {
            if let icon = song.id.icon {
              Image(nsImage: icon).resizable().frame(width: 19, height: 19).offset(x: 4, y: 4)
            }
          }
          .allowsHitTesting(false)
          .accessibilityHidden(true)
        caption
        if let video = song.video {
          Button {
            showVideo(video)
          } label: {
            Image(systemName: "arrow.up.right").font(.system(size: 14, weight: .semibold))
              .foregroundStyle(.black.opacity(0.84)).frame(width: 32, height: 32)
              .background(.white.opacity(0.95), in: Circle())
          }.buttonStyle(.plain).help("Chrome’da videoya git").accessibilityLabel("Videoya git")
        } else {
          HStack(spacing: 4) {
            button(.back, "backward.fill", "Önceki")
            button(
              .play, song.playing ? "pause.fill" : "play.fill", song.playing ? "Duraklat" : "Oynat")
            button(.next, "forward.fill", "Sonraki")
          }
        }
      }
      if song.duration > 0 && song.duration.isFinite {
        ZStack {
          TimeStrip(song: song, seek: seek).id(song.key).transition(.opacity)
        }.animation(reduce ? nil : .easeOut(duration: 0.24), value: song.key)
      }
    }
    .foregroundStyle(.white).padding(.horizontal, 13).padding(.vertical, 12)
    .background {
      // scaledToFill extends beyond the card. Clipping alone only crops pixels.
      GeometryReader { g in
        ZStack {
          Color(red: 0.12, green: 0.18, blue: 0.29)
          art.frame(width: g.size.width, height: g.size.height).clipped().scaleEffect(1.24)
            .blur(radius: 13, opaque: true).saturation(1.45)
          LinearGradient(
            colors: [.black.opacity(0.30), .black.opacity(0.63), .black.opacity(0.42)],
            startPoint: .topLeading, endPoint: .bottomTrailing)
        }.frame(width: g.size.width, height: g.size.height).clipped()
      }
      .allowsHitTesting(false)
      .accessibilityHidden(true)
    }
    .task(id: request) {
      if let image = song.art {
        retainedArt = image
      } else if retainedArt != nil {
        if song.url != nil {
          try? await Task.sleep(for: .milliseconds(650))
        }
        guard !Task.isCancelled else { return }
        retainedArt = nil
      }
    }
    .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
    .contentShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(
        .white.opacity(0.17), lineWidth: 0.7
      ).allowsHitTesting(false))
  }
}
// Lay out the card at its real size, even when only a sliver is visible.
// The outer panel measures the revealed height; text and artwork never squash.
private struct RevealHeight: Layout {
  let fraction: CGFloat
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    guard let view = subviews.first else { return .zero }
    let natural = view.sizeThatFits(.init(width: proposal.width, height: nil))
    return CGSize(width: natural.width, height: natural.height * fraction)
  }
  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    subviews.first?.place(
      at: bounds.origin, anchor: .topLeading,
      proposal: .init(width: bounds.width, height: nil))
  }
}

private struct CardReveal: AnimatableModifier {
  var progress: CGFloat
  var animatableData: CGFloat {
    get { progress }
    set { progress = newValue }
  }
  func body(content: Content) -> some View {
    let amount = min(1, max(0, progress))
    RevealHeight(fraction: amount) {
      content
        .opacity(min(1, Double(amount) * 1.35))
        .scaleEffect(0.975 + 0.025 * amount, anchor: .top)
        .offset(y: -8 * (1 - amount))
    }.clipped()
  }
}

struct Playback: View {
  @ObservedObject var media: Media
  @Environment(\.accessibilityReduceMotion) var reduced
  @State private var progress: CGFloat
  @State private var mounted: Bool
  init(media: Media) {
    self.media = media
    _progress = State(initialValue: media.folded ? 0 : 1)
    _mounted = State(initialValue: !media.folded)
  }
  private func reveal(folded: Bool) {
    if !folded { mounted = true }
    let animation: Animation? = reduced ? nil : .timingCurve(0.30, 0.02, 0.24, 1, duration: 0.32)
    withAnimation(animation, completionCriteria: .removed) {
      progress = folded ? 0 : 1
    } completion: {
      if folded && media.folded && progress == 0 { mounted = false }
    }
  }
  var body: some View {
    VStack(spacing: 0) {
      Button {
        media.folded.toggle()
      } label: {
        HStack(spacing: 7) {
          Image(systemName: "music.note").foregroundStyle(.secondary)
          Text(media.playing ? "Şu an çalıyor" : "Medya").font(.system(size: 13, weight: .semibold))
            .fixedSize()
          if let song = media.songs.first {
            Text(song.name).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(
              .tail
            )
            .contentTransition(.opacity)
            .animation(reduced ? nil : .easeInOut(duration: 0.27), value: song.key)
            .opacity(1 - progress).offset(x: 4 * progress)
            .accessibilityHidden(!media.folded)
          }
          Spacer(minLength: 4)
          Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
            .rotationEffect(.degrees(Double(progress) * 180))
            .frame(width: 28, height: 28).background(.primary.opacity(0.06), in: Circle())
        }.padding(.leading, 4).frame(height: 30).contentShape(Rectangle())
      }.buttonStyle(.plain)
        .help(media.folded ? "Oynatıcıyı göster" : "Oynatıcıyı gizle")
        .accessibilityLabel(media.folded ? "Medyayı genişlet" : "Medyayı daralt")
      VStack(spacing: 9) {
        if mounted {
          cards
        }
      }
      .padding(.top, 9)
      .modifier(CardReveal(progress: progress))
      .allowsHitTesting(!media.folded)
      .accessibilityHidden(media.folded)
    }
    .onChange(of: media.folded) { _, folded in reveal(folded: folded) }
  }
  @ViewBuilder private var cards: some View {
    if media.chromeDenied || media.denied {
      Button(
        media.chromeDenied ? "YouTube için Chrome iznini aç" : "Otomasyon izinlerini aç",
        action: privacy
      ).buttonStyle(.link).font(.caption)
    }
    if media.songs.isEmpty {
      HStack(spacing: 9) {
        Text(
          media.denied
            ? "Oynatıcı için Otomasyon izni gerekli."
            : media.authorizing ? "Oynatıcı bekleniyor…" : "Çalan bir parça yok"
        )
        .font(.system(size: 12)).foregroundStyle(.secondary)
        Spacer()
        ForEach([Player.spotify, .music], id: \.self) { player in
          if let icon = player.icon,
            let url = NSWorkspace.shared.urlForApplication(
              withBundleIdentifier: player.rawValue)
          {
            Button {
              NSWorkspace.shared.open(url)
            } label: {
              Image(nsImage: icon).resizable().frame(width: 26, height: 26)
            }
            .buttonStyle(.plain).help(player.label + " uygulamasını aç")
          }
        }
      }.padding(.horizontal, 12).padding(.vertical, 9).background(
        .primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
    } else {
      ForEach(media.songs) { song in
        PlayingRow(
          song: song, seek: media.seek, showVideo: media.showVideo, transport: media.control)

      }
    }
    if media.chromeFailed {
      Button("Chrome’a ulaşılamadı. Tekrar dene", action: media.refresh).buttonStyle(.link)
        .font(.caption)
    }
    if media.trouble {
      Button("Oynatma komutu iletilemedi. Yenile") {
        media.trouble = false
        media.refresh()
      }.buttonStyle(.link).font(.caption)
    }
  }
  private func privacy() {
    if let url = URL(
      string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
    {
      NSWorkspace.shared.open(url)
    }
  }
}

private final class LevelSlider: NSSlider {
  var onLevel: ((Float) -> Void)?
  private(set) var tracking = false
  private var lastWrite: TimeInterval = 0
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  private var knobOffset: CGFloat = 0
  override func mouseDown(with event: NSEvent) {
    guard isEnabled else { return }
    tracking = true
    lastWrite = 0
    let local = convert(event.locationInWindow, from: nil)
    let knob = (cell as? NSSliderCell)?.knobRect(flipped: isFlipped) ?? .zero
    knobOffset = knob.contains(local) ? local.x - knob.midX : 0
    if !knob.contains(local) { trackPointer(event) }
  }
  override func mouseDragged(with event: NSEvent) {
    guard tracking else { return }
    trackPointer(event)
  }
  override func mouseUp(with event: NSEvent) {
    guard tracking else { return }
    tracking = false
    trackPointer(event)
  }
  private func trackPointer(_ event: NSEvent) {
    let x = convert(event.locationInWindow, from: nil).x - knobOffset
    let inset = max(1, knobThickness / 2)
    let progress = max(0, min(1, (x - bounds.minX - inset) / max(1, bounds.width - 2 * inset)))
    floatValue = Float(userInterfaceLayoutDirection == .rightToLeft ? 1 - progress : progress)
    changed()
  }
  @objc func changed() {
    let now = CACurrentMediaTime()
    if tracking && now - lastWrite < 1.0 / 30 { return }
    lastWrite = now
    onLevel?(floatValue)
  }
}
private struct SystemSlider: NSViewRepresentable {
  let level: Float
  let onLevel: (Float) -> Void
  func makeNSView(context: Context) -> LevelSlider {
    let slider = LevelSlider(frame: .zero)
    slider.minValue = 0
    slider.maxValue = 1
    slider.isContinuous = true
    slider.target = slider
    slider.action = #selector(LevelSlider.changed)
    slider.setAccessibilityLabel("Ses seviyesi")
    slider.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return slider
  }
  func updateNSView(_ slider: LevelSlider, context: Context) {
    if !slider.tracking {
      slider.onLevel = onLevel
      slider.floatValue = level
    }
  }
}

struct AudioBar: View {
  @ObservedObject var volume: Volume
  var body: some View {
    if let pair = volume.outputs.first(where: { $0.value.active }) {
      let source = pair.key
      let output = pair.value
      let shown: Float = output.muted ? 0 : output.level
      HStack(spacing: 10) {
        Button {
          volume.toggleMute(source)
        } label: {
          Image(
            systemName: shown == 0
              ? "speaker.slash.fill"
              : shown < 0.4
                ? "speaker.wave.1.fill"
                : shown < 0.7 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
          )
          .font(.system(size: 14, weight: .medium)).frame(width: 28, height: 26).contentShape(
            Rectangle())
        }.buttonStyle(.plain).help(shown == 0 ? "Önceki ses düzeyine dön" : "Sessize al")
          .accessibilityLabel(shown == 0 ? "Sesi aç" : "Sessize al")
        SystemSlider(level: shown) { volume.change(source, $0) }
          .frame(maxWidth: .infinity).frame(height: 22)
        Text("%\(Int((shown*100).rounded()))").font(.system(size: 12, weight: .medium))
          .monospacedDigit()
          .frame(width: 40, alignment: .trailing).foregroundStyle(.secondary)
      }.padding(.horizontal, 6).help("Ses çıkışı · " + source.rawValue)
    }
  }
}

// Low-cost Core Animation layers animate without redrawing the 3D scene.
struct Pulses: NSViewRepresentable {
  let side: CGFloat
  let tint: NSColor
  let level: Float
  static func strength(_ level: Float, _ index: Int) -> Float {
    guard level > 0 else { return 0 }
    let base: Float = index == 0 ? 0.24 : 0
    return min(1, max(0, base + level * 3 - Float(index)))
  }
  func makeNSView(context: Context) -> NSView {
    let v = NSView(frame: NSRect(x: 0, y: 0, width: 42, height: 42))
    v.wantsLayer = true
    for i in 0..<3 {
      let arc = CAShapeLayer()
      let path = CGMutablePath()
      let a = side < 0 ? CGFloat.pi : CGFloat(0)
      let r = CGFloat(5 + i * 5)
      path.addArc(
        center: CGPoint(x: side < 0 ? 32 : 10, y: 21), radius: r, startAngle: a - 0.72,
        endAngle: a + 0.72, clockwise: false)
      arc.path = path
      arc.lineWidth = 2.2
      arc.lineCap = .round
      arc.fillColor = nil
      arc.strokeColor = tint.cgColor
      v.layer?.addSublayer(arc)
    }
    return v
  }
  static func dismantleNSView(_ view: NSView, coordinator: ()) {
    view.isHidden = true
    view.layer?.sublayers?.forEach { $0.removeAnimation(forKey: "pulse") }
  }
  func updateNSView(_ view: NSView, context: Context) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    for (i, layer) in (view.layer?.sublayers ?? []).enumerated() {
      guard let arc = layer as? CAShapeLayer else { continue }
      let peak = Self.strength(level, i)
      arc.strokeColor = tint.withAlphaComponent(CGFloat(peak)).cgColor
      arc.isHidden = peak == 0
      if peak == 0 {
        arc.removeAnimation(forKey: "pulse")
      } else if arc.animation(forKey: "pulse") == nil {
        let wave = CAKeyframeAnimation(keyPath: "opacity")
        wave.values = [0.12, 0.95, 0.15, 0.12]
        wave.duration = 1.22
        wave.repeatCount = .infinity
        wave.beginTime = floor(CACurrentMediaTime() / 1.22) * 1.22 + Double(i) * 0.15
        arc.add(wave, forKey: "pulse")
      }
    }
  }
}
