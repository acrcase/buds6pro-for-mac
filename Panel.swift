import AppKit
import SwiftUI

let ease = Animation.spring(response: 0.43, dampingFraction: 0.8)

struct Panel: View {
  @ObservedObject var buds: Buds
  @ObservedObject var volume: Volume
  @ObservedObject var media: Media
  let options: () -> Void
  var preview = false
  var resize: ((CGFloat) -> Void)?
  var heightLimit: CGFloat?
  @State private var needsScroll = false
  @Environment(\.accessibilityReduceMotion) var reduced
  @Environment(\.colorScheme) var scheme
  @State private var entered = false
  @State private var hover: Mode?
  @State private var showWaves = true
  @State private var turns = 0.0
  @Namespace private var slide
  var dark: Bool { scheme == .dark }
  var tint: Color {
    switch buds.mode {
    case .transparency: return Color(red: 0.0, green: 0.55, blue: 0.55)
    case .cancel: return Color(red: 0.06, green: 0.43, blue: 0.98)
    default: return .secondary
    }
  }
  var status: String {
    if buds.permissionDenied { return "Bluetooth izni gerekli" }
    if !buds.connected { return buds.requestingAccess ? "Bluetooth bekleniyor…" : "Bağlı değil" }
    if buds.working { return "Bağlanıyor…" }
    return buds.ready ? "Bağlı" : "Yalnızca ses"
  }
  var body: some View {
    let limit = heightLimit ?? ((NSScreen.main?.visibleFrame.height ?? 800) - 46)
    if preview {
      contents.fixedSize(horizontal: false, vertical: true)
    } else {
      // The popover owns the viewport. Never center the newly measured content
      // in a window that still has the previous height.
      GeometryReader { _ in
        if needsScroll {
          ScrollView(.vertical) { measuredContent(limit) }
            .defaultScrollAnchor(.top)
            .scrollBounceBehavior(.basedOnSize)
        } else {
          measuredContent(limit)
        }
      }.frame(width: 366, alignment: .topLeading).clipped()
    }
  }
  private func measuredContent(_ limit: CGFloat) -> some View {
    contents.fixedSize(horizontal: false, vertical: true)
      .onGeometryChange(for: CGFloat.self) {
        ceil($0.size.height)
      } action: { height in
        guard height > 0, height.isFinite else { return }
        if needsScroll != (height > limit) { needsScroll = height > limit }
        resize?(min(height, limit))
      }
  }
  var contents: some View {
    VStack(spacing: 0) {
      HStack(spacing: 8) {
        VStack(alignment: .leading, spacing: 4) {
          Text("Redmi Buds 6 Pro").font(.system(size: 19, weight: .semibold))
          HStack(spacing: 5) {
            Circle().fill(buds.ready ? Color.green : buds.connected ? .orange : .secondary).frame(
              width: 7, height: 7)
            Text(status).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            if let level = buds.systemLevel { Text("·  Mac  %\(level)").font(.caption) }
          }
        }
        Spacer()
        Button {
          if !reduced { withAnimation(.easeInOut(duration: 0.6)) { turns += 360 } }
          buds.refresh()
          volume.update()
          media.refresh()
        } label: {
          Image(systemName: "arrow.clockwise").rotationEffect(.degrees(turns)).frame(
            width: 28, height: 28
          ).background(.primary.opacity(0.06), in: Circle()).contentShape(Rectangle())
        }.disabled(buds.working || buds.pending != nil).help("Bilgileri yenile").accessibilityLabel(
          "Yenile")
        Button(action: options) {
          Image(systemName: "ellipsis").frame(width: 28, height: 28).background(
            .primary.opacity(0.06), in: Circle()
          ).contentShape(Rectangle())
        }.help("buds6pro for mac seçenekleri").accessibilityLabel("Seçenekler")
      }.buttonStyle(.plain).font(.system(size: 14, weight: .medium)).padding(.horizontal, 4)
      hero
      HStack(spacing: 0) {
        battery(0, "Sol", "airpodpro.left")
        divider
        battery(1, "Sağ", "airpodpro.right")
        divider
        battery(2, "Kutu", "earbuds.case.fill")
      }.padding(.vertical, 12).background(card)
      VStack(alignment: .leading, spacing: 9) {
        HStack {
          Text("Gürültü denetimi").font(.system(size: 13, weight: .semibold))
          Spacer()
          if buds.pending != nil { ProgressView().controlSize(.mini) }
        }.padding(.horizontal, 4)
        HStack(spacing: 2) {
          ForEach(Mode.allCases, id: \.self) { item in modeButton(item) }
        }.padding(4).background(
          .primary.opacity(dark ? 0.08 : 0.06), in: RoundedRectangle(cornerRadius: 17))
      }.padding(.top, 13)
      if let message = buds.message {
        Text(message).font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(
          .center
        ).padding(.top, 12)
      }
      if !buds.connected {
        Button(
          buds.permissionDenied ? "Bluetooth iznini yönet" : "Bluetooth ayarlarını aç",
          action: {
            if buds.permissionDenied,
              let url = URL(
                string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth")
            {
              NSWorkspace.shared.open(url)
            } else {
              settings()
            }
          }
        ).buttonStyle(.borderedProminent).padding(
          .top, 14)
      }
      AudioBar(volume: volume).padding(.top, 12)
      Divider().padding(.vertical, 12)
      Playback(media: media)
    }
    .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 15).frame(width: 366)
    .background {
      ZStack {
        if preview {
          Color(nsColor: .windowBackgroundColor)
        } else {
          Rectangle().fill(.ultraThinMaterial)
        }
        RadialGradient(
          colors: [tint.opacity(dark ? 0.25 : 0.17), tint.opacity(0)],
          center: UnitPoint(x: 0.5, y: 0.22), startRadius: 15, endRadius: 195)
      }.allowsHitTesting(false)
    }
    .animation(reduced ? nil : ease, value: buds.mode)
    .onAppear { if !preview { withAnimation(reduced ? nil : ease) { entered = true } } }
    .onChange(of: media.songs.contains { $0.video != nil }, initial: true) { _, needed in
      if !preview && buds.visible { volume.observeActivity(chrome: needed) }
    }
    .onDisappear { entered = false }
    .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
      if buds.visible { volume.update() }
    }
  }
  var hero: some View {
    let pose = buds.pose
    let active =
      media.showsWaves(
        outputRunning: volume.outputs[.buds]?.running == true,
        chromeRunning: volume.chromeRunning)
      && volume.outputs[.buds]?.active == true
      && volume.outputs[.buds]?.muted == false && (volume.outputs[.buds]?.level ?? 0) > 0
    return ZStack {
      ForEach(0..<3, id: \.self) { i in
        Ellipse().stroke(tint.opacity(0.20 - Double(i) * 0.043), lineWidth: 0.94)
          .frame(width: CGFloat(163 + i * 54), height: CGFloat(58 + i * 22)).offset(y: 12)
      }
      Ellipse().fill(Color.black.opacity(dark ? 0.34 : 0.17)).frame(width: 94, height: 9).blur(
        radius: 5
      ).offset(y: 66)
      BudModel(pose: pose, reduced: reduced, connected: buds.ready, rest: { showWaves = $0 })
        .frame(width: 334, height: 158)
        .accessibilityLabel("Redmi Buds 6 Pro, üç boyutlu görünüm")
      if active && !reduced && showWaves {
        ForEach([-1, 1], id: \.self) { side in
          if !(side < 0 ? pose.left : pose.right) {
            Pulses(
              side: -CGFloat(side), tint: NSColor(tint), level: volume.outputs[.buds]?.level ?? 0
            ).frame(width: 42, height: 42)
              .offset(x: CGFloat(side) * 32, y: -24).allowsHitTesting(false).transition(.identity)
          }
        }
      }
    }.frame(height: 158).opacity(buds.connected ? 1 : 0.65)
  }
  var card: some View {
    RoundedRectangle(cornerRadius: 17).fill(.white.opacity(dark ? 0.085 : 0.60))
      .overlay(
        RoundedRectangle(cornerRadius: 17).stroke(
          .white.opacity(dark ? 0.09 : 0.56), lineWidth: 0.7))
  }
  var divider: some View { Rectangle().fill(.primary.opacity(0.10)).frame(width: 1, height: 30) }
  func battery(_ i: Int, _ label: String, _ symbol: String) -> some View {
    let last = i == 2 && buds.cells[i] == nil && buds.lastCase != nil
    let cell = last ? buds.lastCase?.0 : buds.cells[i]
    let color: Color =
      (cell?.percent ?? 99) <= 15
      ? .red
      : (cell?.percent ?? 99) <= 30
        ? .orange : (dark ? .green : Color(red: 0.06, green: 0.71, blue: 0.36))
    let reading = cell.map { "%\($0.percent)" } ?? "—"
    return HStack(spacing: 8) {
      ZStack {
        Circle().stroke(.secondary.opacity(0.21), lineWidth: 3)
        Circle().trim(
          from: 0, to: CGFloat(entered || preview || reduced ? cell?.percent ?? 0 : 0) / 100
        )
        .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(
          .degrees(-90)
        )
        .animation(reduced ? nil : .easeInOut(duration: 0.68), value: cell)
        Image(systemName: cell?.charging == true && !last ? "bolt.fill" : symbol)
          .font(.system(size: i == 2 ? 14 : 17, weight: .medium)).foregroundStyle(
            cell == nil ? .secondary : .primary)
      }.frame(width: 33, height: 33)
      VStack(alignment: .leading, spacing: 1) {
        Text(last ? "Kutu · son" : label).font(.system(size: 11, weight: .medium)).foregroundStyle(
          .secondary)
        Text(reading).font(.system(size: 14, weight: .semibold)).monospacedDigit()
          .contentTransition(.numericText())
      }
    }.frame(maxWidth: .infinity).opacity(last ? 0.7 : 1)
      .help(
        last
          ? "Son okuma " + (buds.lastCase?.1.formatted(date: .omitted, time: .shortened) ?? "")
          : cell == nil
            ? (i == 2
              ? "Kutu pili için kapağı açıp bir kulaklığı kutuya yerleştir."
              : "Pil bilgisi alınamadı.") : (cell!.charging ? "Şarj oluyor" : label + " " + reading)
      )
      .accessibilityElement(children: .combine)
  }
  func modeButton(_ m: Mode) -> some View {
    let selected = buds.ready && buds.mode == m
    return Button {
      buds.select(m)
    } label: {
      VStack(spacing: 6) {
        Image(
          systemName: m == .cancel ? "waveform.slash" : m == .transparency ? "waveform" : "power"
        )
        .symbolEffect(.bounce, value: !reduced && selected)
        .font(.system(size: 19, weight: .medium))
        Text(m.title).lineLimit(1).font(.system(size: 11.5, weight: .medium)).minimumScaleFactor(
          0.87)
      }.frame(maxWidth: .infinity).frame(width: m == .cancel ? 126 : nil, height: 54)
        .foregroundStyle(selected ? Color.white : Color.primary.opacity(buds.ready ? 0.83 : 0.4))
        .background {
          if selected {
            RoundedRectangle(cornerRadius: 13).fill((m == .off ? Color.gray : tint).gradient)
              .matchedGeometryEffect(id: "active", in: slide)
              .shadow(color: tint.opacity(0.21), radius: 4, y: 2)
          } else if hover == m && buds.ready {
            RoundedRectangle(cornerRadius: 13).fill(.primary.opacity(0.06))
          }
        }.contentShape(Rectangle())
    }.buttonStyle(.plain).disabled(!buds.ready || buds.pending != nil)
      .onHover { hover = $0 ? m : nil }
      .accessibilityAddTraits(selected ? .isSelected : [])
  }
}
func settings() {
  if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") {
    NSWorkspace.shared.open(url)
  }
}
