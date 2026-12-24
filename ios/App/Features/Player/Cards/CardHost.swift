import SwiftUI

/// Draws the open card. Its bed starts as the button that was tapped and
/// grows into the card; the content comes with opacity and blur.
struct CardHost: View {
    let ui: PlayerUI
    let metrics: PlayerMetrics
    @State private var isOpen = false
    @State private var height: CGFloat = 0

    var body: some View {
        ZStack {
            if ui.card != nil {
                Color.clear.contentShape(.rect)
                    .onTapGesture { ui.closeCard() }
                    .accessibilityElement().accessibilityLabel(L("common.close")).accessibilityAddTraits(.isButton)
                    .accessibilityAction { ui.closeCard() }
                    .accessibilityIdentifier("player.card.close")
            }
            if let kind = ui.drawnCard {
                card(kind).id(kind)
            }
        }
        .onChange(of: ui.card) { _, now in now == nil ? shrink() : begin(now!) }
    }

    private func card(_ kind: PlayerCardKind) -> some View {
        _ = ui.anchorMoves
        let from = ui.anchors[kind] ?? CGRect(x: metrics.size.width / 2 - 20, y: metrics.size.height - 80, width: 40, height: 40)
        let to = target(kind, from)
        // With less motion it only fades, in its place.
        let isLarge = isOpen || Motion.isReduced, r = isLarge ? to : from
        let shape = RoundedRectangle(cornerRadius: isLarge ? 28 : from.height / 2, style: .continuous)
        let upwards = from.midY > metrics.size.height / 2
        // The corner on the button stays where it is.
        let corner = Alignment(horizontal: from.midX < metrics.size.width / 2 ? .leading : .trailing, vertical: upwards ? .bottom : .top)
        return Color.clear
            .overlay(alignment: corner) {
                CardScroll(limit: limit(from), height: $height) { CardContent(kind: kind, ui: ui) }
                    .frame(width: to.width)
                    .opacity(isOpen ? 1 : 0).blur(radius: isOpen || Motion.isReduced ? 0 : 10)
            }
            .overlay(alignment: corner) {
                Icon(kind.icon, size: 21).foregroundStyle(.white).frame(width: from.width, height: from.height)
                    .opacity(isLarge ? 0 : 1).allowsHitTesting(false)
            }
            .frame(width: r.width, height: r.height)
            .clipShape(shape)
            .playerBed(shape, isDense: true)
            .position(x: r.midX, y: r.midY)
            .opacity(Motion.isReduced && !isOpen ? 0 : ui.isAdjusting ? 0.28 : 1)
            .motion(.quick, value: ui.isAdjusting)
            .onChange(of: height > 0, initial: true) { _, known in if known, !isOpen, ui.card == kind { grow() } }
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityAction(.escape) { ui.closeCard() }
            .accessibilityIdentifier("player.card")
    }

    private func width(_ kind: PlayerCardKind) -> CGFloat {
        let wide = metrics.isLandscape && !metrics.isPad
        let w: CGFloat = switch kind {
        case .speed, .picture: 320
        case .subtitles: wide ? 660 : 350
        // As wide as what is on the shelf.
        case .episodes: wide && !ui.session.queue.isPlain ? shelf(ui.session.queue.items.count) : 350
        case .chapters: wide ? shelf(ui.engine.chapters.count) : 350
        case .audio, .danmaku, .channels: 350
        }
        return min(w, metrics.size.width - max(12, metrics.insets.leading) - max(12, metrics.insets.trailing))
    }

    private func shelf(_ n: Int) -> CGFloat { min(700, max(320, CGFloat(n) * 178 + 22)) }

    private func limit(_ from: CGRect) -> CGFloat {
        let up = from.midY > metrics.size.height / 2
        let room = up ? from.maxY - metrics.top : metrics.size.height - from.minY - metrics.bottom
        return min(room, metrics.isLandscape && !metrics.isPad ? room : metrics.size.height * 0.62)
    }

    private func target(_ kind: PlayerCardKind, _ from: CGRect) -> CGRect {
        let w = width(kind), h = max(44, min(height, limit(from)))
        let left = max(12, metrics.insets.leading), right = metrics.size.width - max(12, metrics.insets.trailing) - w
        // Its corner lies on the button.
        let x = from.midX < metrics.size.width / 2 ? from.minX : from.maxX - w
        let up = from.midY > metrics.size.height / 2
        return CGRect(x: min(max(x, left), max(left, right)), y: up ? from.maxY - h : from.minY, width: w, height: h)
    }

    private var movement: Animation { Motion.isReduced ? .easeOut(duration: 0.18) : .spring(duration: 0.38, bounce: 0.14) }

    private func begin(_ kind: PlayerCardKind) {
        if ui.drawnCard == kind { grow(); return }
        isOpen = false
        height = 0
        ui.drawnCard = kind
    }

    private func grow() { withAnimation(movement) { isOpen = true } }

    private func shrink() {
        let going = ui.drawnCard
        withAnimation(.smooth(duration: 0.28), completionCriteria: .logicallyComplete) { isOpen = false } completion: {
            if ui.card == nil, ui.drawnCard == going { ui.drawnCard = nil }
        }
    }
}

/// As tall as what is in it, up to a limit; then it scrolls.
private struct CardScroll<Content: View>: View {
    let limit: CGFloat
    @Binding var height: CGFloat
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView {
            content.frame(maxWidth: .infinity)
                .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { h in
                    if height == 0 { height = h } else { withMotion(.layout) { height = h } }
                }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .frame(height: max(44, min(height == 0 ? limit : height, limit)))
    }
}

private struct CardContent: View {
    let kind: PlayerCardKind
    let ui: PlayerUI
    var body: some View {
        switch kind {
        case .speed: SpeedCard(ui: ui)
        case .audio: AudioCard(ui: ui)
        case .subtitles: SubtitleCard(ui: ui)
        case .danmaku: DanmakuCard(ui: ui)
        case .episodes: EpisodesCard(ui: ui)
        case .chapters: ChaptersCard(ui: ui)
        case .picture: PictureCard(ui: ui)
        case .channels: ChannelsCard(ui: ui)
        }
    }
}

// MARK: Pieces of cards

struct CardTitle: View {
    let title: String
    var body: some View {
        Text(verbatim: title).font(.system(.headline, weight: .semibold)).foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 8)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A choice: name, details below, a tick. The bed glides to the chosen one.
struct CardRow: View {
    let title: String
    var details: [String] = []
    let isOn: Bool
    let space: Namespace.ID
    let action: () -> Void

    var body: some View {
        Button {
            guard !isOn else { return }
            Haptics.select()
            withMotion(.glide) { action() }
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title).font(.system(.callout, weight: isOn ? .semibold : .regular)).foregroundStyle(.white).multilineTextAlignment(.leading)
                    if !details.isEmpty {
                        FlowLayout(spacing: 8) { ForEach(details, id: \.self) { Text(verbatim: $0) } }
                            .font(.system(.caption)).foregroundStyle(.white.opacity(0.62))
                    }
                }
                Spacer(minLength: 0)
                if isOn { Icon(.check, size: 18).foregroundStyle(.white).blurFade() }
            }
            .padding(.horizontal, 14).padding(.vertical, 8).frame(minHeight: 44)
            .background { if isOn { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.13)).matchedGeometryEffect(id: "bed", in: space) } }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}

/// − value + ; a tap on the value sets it back to zero.
struct DelayStepper: View {
    let title: String
    let value: Double
    let step: Double
    var range: ClosedRange<Double> = -60...60
    let set: (Double) -> Void

    var body: some View {
        HStack(spacing: 4) {
            Text(verbatim: title).font(.system(.callout)).foregroundStyle(.white)
            Spacer(minLength: 8)
            button(.minus, L("player.delay.earlier"), -step)
            Button { change(to: 0) } label: {
                Text(verbatim: L("player.delay.seconds", ["sec": PlayerText.signed(value)])).font(.system(.callout, weight: .medium)).foregroundStyle(.white)
                    .rolling(value).frame(minWidth: 74, minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityHint(L("player.delay.clickToReset"))
            button(.plus, L("player.delay.later"), step)
        }
        .padding(.leading, 20).padding(.trailing, 12)
    }

    private func change(to v: Double) { Haptics.select(); set(min(max((v * 100).rounded() / 100, range.lowerBound), range.upperBound)) }

    private func button(_ icon: IconName, _ label: String, _ d: Double) -> some View {
        Button { change(to: value + d) } label: {
            Icon(icon, size: 18).foregroundStyle(.white).frame(width: 34, height: 34).background(.white.opacity(0.13), in: .circle).frame(width: 40, height: 40)
        }
        .buttonStyle(PressStyle(scale: 0.88)).buttonRepeatBehavior(.enabled).accessibilityLabel(label)
    }
}

struct CardLine: View {
    var body: some View { Rectangle().fill(.white.opacity(0.1)).frame(height: 0.5).padding(.horizontal, 20).padding(.vertical, 6) }
}
