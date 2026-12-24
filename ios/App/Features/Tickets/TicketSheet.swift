import CoreMotion
import Photos
import SwiftUI

/// One pass, new or out of the 票夹: it leans with the phone, takes stars, a
/// line and a colour, and leaves its stub behind when it goes into the wallet.
struct TicketSheet: View {
    let opened: Tickets.Opened
    @State private var ticket: API.Ticket
    @State private var art: PassArt?
    /// The poster's own colour.
    @State private var auto = ""
    @State private var tear: Tear
    @State private var isBusy = false
    @State private var isDirty = false
    @State private var asksDelete = false
    @State private var size = CGSize(width: 402, height: 800)
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isWriting: Bool

    enum Tear { case attached, tearing, gone }
    private static let colors = ["#b23a2f", "#c2662d", "#3f7a4f", "#2f5f9e", "#7a3f8f", "#1c1c1f"]

    /// Closes it where UIKit has presented it: the wallet.
    private let close: (() -> Void)?

    init(_ o: Tickets.Opened, close: (() -> Void)? = nil) {
        opened = o
        self.close = close
        _ticket = State(initialValue: o.ticket)
        _tear = State(initialValue: o.isNew ? .attached : .gone)
    }

    private var isNew: Bool { ticket.id.isEmpty }
    private var color: String { ticket.color.isEmpty ? auto : ticket.color }

    var body: some View {
        let wide = size.width > 640
        SheetPage(L(isNew && opened.greets ? "ticket.sheet.finished" : "ticket.sheet.newTitle"), close: close) {
            ScrollView {
                let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 44)) : AnyLayout(VStackLayout(spacing: 26))
                layout {
                    pass.frame(width: min(PassPainter.width, size.width - 44))
                    controls.frame(maxWidth: wide ? 340 : 480)
                }
                .padding(.horizontal, 22).padding(.top, 10).padding(.bottom, 40).frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(.canvas)
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .presentationSizing(.page)
        .task {
            let a = opened.isNew ? await PassStore.art(poster: opened.poster, logo: opened.logo) : await PassStore.art(poster: Tickets.shared.image(ticket.poster), logo: Tickets.shared.image(ticket.logo))
            let c = a.poster.flatMap(PassPainter.color) ?? PassPainter.fallback(ticket.title)
            withMotion(.layout) { auto = c; art = a }
        }
        .onDisappear { keep() }
        .accessibilityIdentifier("ticket.sheet")
    }

    // MARK: The pass

    private var pass: some View {
        ZStack {
            if let art {
                let v = PassView(ticket, color: color)
                Leaning {
                    VStack(spacing: 0) {
                        Painted(view: v, art: art, part: .body)
                        if tear != .gone {
                            Painted(view: v, art: art, part: .stub)
                                .rotationEffect(.degrees(tear == .tearing ? 11 : 0), anchor: .topLeading)
                                .offset(x: tear == .tearing ? -18 : 0, y: tear == .tearing ? 300 : 0)
                                .opacity(tear == .tearing ? 0 : 1)
                        }
                    }
                }
                .accessibilityElement().accessibilityLabel([ticket.title, v.sub, v.start + " " + v.end, v.fields.map { $0.label + " " + $0.value }.joined(separator: ", ")].joined(separator: ", ")).accessibilityIdentifier("ticket.pass")
                .transition(.asymmetric(insertion: .modifier(active: Rise(shown: false), identity: Rise(shown: true)), removal: .opacity))
            } else { Color.clear.frame(height: 560) }
        }
    }

    private struct Rise: ViewModifier {
        let shown: Bool
        func body(content: Content) -> some View { content.offset(y: shown || Motion.isReduced ? 0 : 90).scaleEffect(shown || Motion.isReduced ? 1 : 0.92).opacity(shown ? 1 : 0) }
    }

    private struct Painted: View {
        let view: PassView, art: PassArt, part: PassPainter.Part
        var body: some View { Image(uiImage: PassPainter.image(view, art, part)).resizable().scaledToFit() }
    }

    // MARK: What can be done

    private var controls: some View {
        VStack(alignment: .leading, spacing: 22) {
            field(L("ticket.sheet.rating")) { Stars(value: Binding { ticket.rating } set: { edit(\.rating, $0) }) }
            field(L("ticket.sheet.review")) {
                TextField(L("ticket.sheet.reviewPlaceholder"), text: Binding { ticket.review } set: { edit(\.review, String($0.replacingOccurrences(of: "\n", with: " ").prefix(140))) })
                    .focused($isWriting).submitLabel(.done).foregroundStyle(.ink1)
                    .padding(.horizontal, 16).frame(minHeight: 48).background(.raised, in: .rect(cornerRadius: 16, style: .continuous))
                    // All of the box, not the line of text alone.
                    .contentShape(.rect).onTapGesture { isWriting = true }.accessibilityIdentifier("ticket.review")
            }
            field(L("ticket.sheet.color")) {
                HStack(spacing: 0) {
                    ForEach([auto] + Self.colors.filter { $0 != auto }, id: \.self) { c in
                        let on = color == c
                        Button { Haptics.select(); edit(\.color, c) } label: {
                            Circle().fill(Color(hex: c.isEmpty ? "#3d3d48" : c)).frame(width: 30, height: 30)
                                .padding(4).overlay { Circle().strokeBorder(.ink1, lineWidth: on ? 2 : 0) }
                                .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                        }
                        .buttonStyle(PressStyle(scale: 0.9))
                        .accessibilityLabel(c == auto ? L("ticket.sheet.colorAuto") : c).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .motion(.quick, value: color)
            }
            if isNew || tear != .gone {
                PrimaryButton(L("ticket.sheet.add"), icon: .ticket) { add() }.frame(maxWidth: .infinity).disabled(isBusy || art == nil).accessibilityIdentifier("ticket.add")
            }
            HStack(spacing: 12) {
                if let art {
                    let v = PassView(ticket, color: color), stub = tear == .attached
                    ShareLink(item: PassFile(view: v, art: art, attached: stub, name: L("ticket.fileName", ["title": ticket.title]) + " " + v.stubNo.dropFirst(4)), preview: SharePreview(ticket.title, image: Image(systemName: "ticket"))) { pill(.share, L("ticket.share")) }
                        .accessibilityIdentifier("ticket.share")
                    Button { photo(v, art, stub) } label: { pill(.image, L("ticket.photo")) }
                }
                if !isNew { Button { asksDelete = true } label: { pill(.trash, L("common.remove")) }.accessibilityIdentifier("ticket.delete") }
            }
            .buttonStyle(PressStyle())
        }
        .confirmationDialog(L("ticket.deleteAsk", ["title": ticket.title]), isPresented: $asksDelete, titleVisibility: .visible) {
            Button(L("ticket.sheet.delete"), role: .destructive) {
                isDirty = false
                Task { do { try await Tickets.shared.delete(ticket.id); if let close { close() } else { dismiss() } } catch { Toast.error(error.localizedDescription) } }
            }
        }
    }

    private func field(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) { Text(verbatim: title).font(.system(.footnote, weight: .semibold)).foregroundStyle(.ink3); content() }
    }

    private func pill(_ i: IconName, _ s: String) -> some View {
        VStack(spacing: 6) { Icon(i, size: 22); Text(verbatim: s).font(.system(.caption, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8) }
            .foregroundStyle(.ink1).frame(maxWidth: .infinity, minHeight: 62).background(.raised, in: .rect(cornerRadius: 18, style: .continuous)).contentShape(.rect)
    }

    private func edit<V: Equatable>(_ p: WritableKeyPath<API.Ticket, V>, _ v: V) {
        guard ticket[keyPath: p] != v else { return }
        ticket[keyPath: p] = v
        isDirty = true
    }

    private func add() {
        guard !isBusy else { return }
        isBusy = true; isWriting = false
        Task {
            defer { isBusy = false }
            do {
                var t = ticket
                (t.color, t.logo) = (color, opened.logo)
                let saved = try await Tickets.shared.save(t, poster: opened.poster)
                Haptics.success()
                isDirty = false
                withAnimation(Motion.isReduced ? .easeOut(duration: 0.2) : .timingCurve(0.5, 0, 0.9, 0.6, duration: 0.62)) { tear = .tearing }
                try? await Task.sleep(for: .milliseconds(620))
                withMotion(.layout) { ticket = saved; tear = .gone }
                Toast.show(L("ticket.cue.made"), icon: .check)
            } catch { Toast.error(error.localizedDescription) }
        }
    }

    /// Stars, words and colour of a saved one.
    private func keep() {
        guard isDirty, !isNew else { return }
        isDirty = false
        let t = ticket
        Task { do { _ = try await Tickets.shared.save(t) } catch { Toast.error(error.localizedDescription) } }
    }

    private func photo(_ v: PassView, _ art: PassArt, _ attached: Bool) {
        Task {
            let i = await Task.detached { PassPainter.image(v, art, .whole(attached: attached)).pngData() }.value
            guard let i else { return }
            do {
                try await PHPhotoLibrary.shared().performChanges { @Sendable in PHAssetCreationRequest.forAsset().addResource(with: .photo, data: i, options: nil) }
                Haptics.success(); Toast.show(L("pl.shotSaved"), icon: .image)
            } catch { Toast.error(L(PHPhotoLibrary.authorizationStatus(for: .addOnly) == .denied ? "pl.shotDenied" : "player.shotFailed")) }
        }
    }
}

nonisolated private struct PassFile: Transferable, Sendable {
    let view: PassView, art: PassArt, attached: Bool, name: String
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { p in PassPainter.image(p.view, p.art, .whole(attached: p.attached)).pngData() ?? Data() }
            .suggestedFileName { $0.name + ".png" }
    }
}

/// Half stars: a tap, or a finger that slides over them.
private struct Stars: View {
    @Binding var value: Double
    private let side: CGFloat = 34, gap: CGFloat = 8
    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: gap) {
                ForEach(0..<5, id: \.self) { i in
                    let part = min(1, max(0, value - Double(i)))
                    Icon(.star, style: .solid, size: side).foregroundStyle(.controlPressed)
                        .overlay(alignment: .leading) { Icon(.star, style: .solid, size: side).foregroundStyle(Color(hex: "#F5B423")).mask(alignment: .leading) { Rectangle().frame(width: side * part) } }
                }
            }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in set(at(g.location.x), isTap: false) }.onEnded { g in
                if abs(g.translation.width) < 4, at(g.startLocation.x) == before { set(0, isTap: true) }
                before = value
            })
            Text(verbatim: value > 0 ? String(format: "%.1f", value) : " ").font(.system(.title3, weight: .semibold)).rolling(value).foregroundStyle(.ink2)
        }
        .motion(.quick, value: value)
        .onAppear { before = value }
        .accessibilityElement().accessibilityLabel(L("ticket.sheet.rating")).accessibilityValue(String(format: "%.1f", value)).accessibilityIdentifier("ticket.stars")
        .accessibilityAdjustableAction { d in set(value + (d == .increment ? 0.5 : -0.5), isTap: false); before = value }
    }
    /// The same again takes them away.
    @State private var before = 0.0
    private func at(_ x: CGFloat) -> Double { let n = Double(x / (side + gap)); return min(5, max(0.5, (n * 2).rounded(.up) / 2)) }
    private func set(_ v: Double, isTap: Bool) { let v = min(5, max(0, v)); if v != value { Haptics.select(); value = v } }
}

/// Leans with the phone and under the finger, with light that runs over it.
private struct Leaning<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var finger = CGSize.zero
    @State private var motion = Tilt()
    var body: some View {
        let x = Motion.isReduced ? 0 : max(-1, min(1, finger.width / 160 + motion.x)), y = Motion.isReduced ? 0 : max(-1, min(1, finger.height / 220 + motion.y))
        let body = content
        body
            .overlay {
                LinearGradient(stops: [.init(color: .clear, location: 0.3), .init(color: .white.opacity(0.24), location: 0.5), .init(color: .clear, location: 0.7)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .scaleEffect(2.4).offset(x: x * 260, y: y * 260).opacity(min(1, abs(x) + abs(y)) * 0.9).mask { body }.allowsHitTesting(false)
            }
            .rotation3DEffect(.degrees(x * 9), axis: (0, 1, 0), perspective: 0.5).rotation3DEffect(.degrees(-y * 7), axis: (1, 0, 0), perspective: 0.5)
            .shadow(color: .black.opacity(0.24), radius: 22, x: -x * 10, y: 14)
            .gesture(Sideways { t in if let t { finger = t } else { withAnimation(.spring(duration: 0.6, bounce: 0.4)) { finger = .zero } } })
            .onAppear { motion.start() }.onDisappear { motion.stop() }
    }
}

/// A finger that starts sideways; up and down stays the page's. nil: it let go.
private struct Sideways: UIGestureRecognizerRepresentable {
    let moved: (CGSize?) -> Void
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Judge { Judge() }
    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer { let g = UIPanGestureRecognizer(); g.delegate = context.coordinator; g.maximumNumberOfTouches = 1; return g }
    func handleUIGestureRecognizerAction(_ g: UIPanGestureRecognizer, context: Context) {
        let t = g.translation(in: g.view)
        moved(g.state == .changed || g.state == .began ? CGSize(width: t.x, height: t.y) : nil)
    }
    final class Judge: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let p = g as? UIPanGestureRecognizer else { return true }
            let v = p.velocity(in: p.view)
            return abs(v.x) > abs(v.y) * 1.3
        }
    }
}

@Observable
private final class Tilt {
    private(set) var x = 0.0
    private(set) var y = 0.0
    @ObservationIgnored private let manager = CMMotionManager()
    @ObservationIgnored private var first: (Double, Double)?
    func start() {
        guard manager.isDeviceMotionAvailable, !Motion.isReduced else { return }
        manager.deviceMotionUpdateInterval = 1 / 60
        manager.startDeviceMotionUpdates(to: .main) { [weak self] m, _ in
            guard let self, let a = m?.attitude else { return }
            // From how it is held; it comes back there slowly.
            let f = first ?? (a.roll, a.pitch)
            first = (f.0 + (a.roll - f.0) * 0.01, f.1 + (a.pitch - f.1) * 0.01)
            x += (max(-1, min(1, (a.roll - f.0) * 1.8)) - x) * 0.2
            y += (max(-1, min(1, (a.pitch - f.1) * 1.8)) - y) * 0.2
        }
    }
    func stop() { manager.stopDeviceMotionUpdates(); first = nil }
}
