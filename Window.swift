import AppKit
import SwiftUI

struct AppInfo: Identifiable, Equatable {
    let id: String      // bundle identifier
    let name: String
    let icon: NSImage
    static func == (a: AppInfo, b: AppInfo) -> Bool { a.id == b.id }
}

/// One window on a desktop.
struct WindowItem: Identifiable, Equatable {
    let id: UInt32
    let app: AppInfo
    let title: String?     // nil until its desktop has been shown once
    let number: Int?       // set when the app has several windows on this desktop
    let allHere: Bool      // several windows, and all of them on this desktop

    var label: String {
        if let title = title { return "\(app.name): " + (title.count > 50 ? title.prefix(49) + "…" : title) }
        return number.map { "\(app.name), window \($0)" } ?? app.name
    }
}

/// What the window shows. The app delegate fills it in and carries out every change.
final class Board: ObservableObject {
    @Published var layout: Layout?
    @Published var windows: [UInt64: [WindowItem]] = [:]
    @Published var guarded: [AppInfo] = []
    @Published var running: [AppInfo] = []
    @Published var openAtLogin = false
    @Published var locked = true
    @Published var showWelcome = false
    @Published var log = ""
    @Published var macOSReorders = false   // macOS shuffles desktops by recent use
    @Published var canSeeMissionControl = true
    @Published var message = ""
    @Published var dragged: Dragged?       // what you are dragging in the window right now
    weak var app: AppDelegate?

    /// Remembers what is being dragged until the mouse button comes up.
    func startDrag(_ item: Dragged) -> NSItemProvider {
        app?.log("drag started: \(item)")
        DispatchQueue.main.async { withAnimation(.easeOut(duration: 0.15)) { self.dragged = item } }
        dragWatch?.invalidate()
        let watch = Timer(timeInterval: 0.15, repeats: true) { [weak self] timer in
            guard NSEvent.pressedMouseButtons & 1 == 0 else { return }
            timer.invalidate()
            // The drop itself arrives just after the button comes up.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                if self?.dragWatch === timer { withAnimation(.easeOut(duration: 0.2)) { self?.dragged = nil } }
            }
        }
        dragWatch = watch
        RunLoop.main.add(watch, forMode: .common)
        return NSItemProvider(object: "DeskGroups" as NSString)
    }
    private var dragWatch: Timer?
}

enum Dragged: Equatable {
    case window(UInt32)
    case desktop(UInt64)
}

/// Settings kept by the window itself.
enum Prefs {
    static let iconSize = "iconSize"
    static let iconRange = 20.0...72.0
    static let normalIcon = 40.0
    static let ontoFullScreen = "dropOnFullScreen"
    static var allowsFullScreen: Bool { UserDefaults.standard.bool(forKey: ontoFullScreen) }
}

/// Takes what is dragged inside the window. Places that can't take it show the "not allowed" pointer.
private struct Catcher: DropDelegate {
    let board: Board
    @Binding var targeted: Bool
    let accepts: (Dragged) -> Bool
    let take: (Dragged) -> Bool

    private var item: Dragged? { board.dragged.flatMap { accepts($0) ? $0 : nil } }
    func validateDrop(info: DropInfo) -> Bool { board.dragged != nil }
    func dropEntered(info: DropInfo) { show(item != nil) }
    func dropExited(info: DropInfo) { show(false) }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: item == nil ? .forbidden : .move) }
    func performDrop(info: DropInfo) -> Bool {
        show(false)
        guard let item = item else { return false }
        return take(item)
    }
    private func show(_ on: Bool) { withAnimation(.spring(duration: 0.25)) { targeted = on } }
}

private let palette: [Color] = [.blue, .green, .purple, .orange, .pink, .teal, .indigo, .red, .brown]
func groupColor(_ group: Int) -> Color { palette[group % palette.count] }

/// The group's colour as a soft sky: deeper on one side, lighter on the other.
func groupSky(_ group: Int) -> [NSColor] {
    let base = NSColor(groupColor(group)).usingColorSpace(.sRGB) ?? .systemBlue
    return [base.blended(withFraction: 0.28, of: .black) ?? base, base, base.blended(withFraction: 0.3, of: .white) ?? base, base]
}

// MARK: Scenery

/// Colours that go with the scene, each with a day and a night version.
enum Sky {
    static let card = pick(day: (1, 1, 1), night: (0.10, 0.13, 0.22))
    static let glassTile = pick(day: (1, 1, 1), night: (0.75, 0.82, 1), alpha: (0.38, 0.10))
    static let quiet = pick(day: (0.27, 0.34, 0.44), night: (0.72, 0.78, 0.88))   // secondary text on a card
    static let onSky = pick(day: (0.03, 0.13, 0.30), night: (0.95, 0.97, 1))      // text straight on the sky

    private static func pick(day: (CGFloat, CGFloat, CGFloat), night: (CGFloat, CGFloat, CGFloat),
                             alpha: (day: CGFloat, night: CGFloat) = (1, 1)) -> Color {
        Color(nsColor: NSColor(name: nil) { look in
            let dark = look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let c = dark ? night : day
            return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: dark ? alpha.night : alpha.day)
        })
    }
}

/// A pane of glass: the scene shows through, blurred enough that text stays readable on it.
/// With "Reduce transparency" on it is a plain solid card.
private struct CloudCard: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var solid
    let wash: Color
    let strength: Double
    let edge: Color
    let line: CGFloat
    let radius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                ZStack {
                    if solid {
                        shape.fill(Sky.card)
                    } else {
                        shape.fill(.ultraThinMaterial)
                        shape.fill(Sky.card.opacity(0.22))
                    }
                    shape.fill(wash.opacity(strength))
                    if !solid {      // light falling on the glass from above
                        shape.fill(LinearGradient(colors: [.white.opacity(0.10), .white.opacity(0.0)], startPoint: .top, endPoint: .center))
                    }
                }
            }
            .overlay {
                ZStack {
                    shape.strokeBorder(edge, lineWidth: line)
                    if !solid {
                        shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.06), .white.opacity(0.18)],
                                                          startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                    }
                }
                .allowsHitTesting(false)
            }
    }
}

extension View {
    func cloudCard(wash: Color = .clear, strength: Double = 0, edge: Color = .white.opacity(0.35),
                   line: CGFloat = 1, radius: CGFloat = 16) -> some View {
        modifier(CloudCard(wash: wash, strength: strength, edge: edge, line: line, radius: radius))
    }
}

/// Blue sky, drifting clouds and mountains; dusk with stars in dark mode. The sky and the mountains
/// are still pictures, drawn again only when the size or the appearance changes.
struct SkyScene: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let night = scheme == .dark
        ZStack {
            Canvas { context, size in Scenery(size: size, night: night).sky(context) }
            CloudDrift(look: night ? .night : .day, height: 330, cloud: 210, speed: 4, seed: 11).opacity(0.7)
            CloudDrift(look: night ? .night : .day, height: 430, cloud: 330, speed: 9, seed: 29)
            Canvas { context, size in Scenery(size: size, night: night).land(context) }
        }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The same "random" numbers every time, so the scene never jumps when it is drawn again.
private struct Dice {
    var state: UInt64
    mutating func roll(_ low: CGFloat = 0, _ high: CGFloat = 1) -> CGFloat {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return low + (high - low) * CGFloat(state >> 40) / CGFloat(1 << 24)
    }
}

/// A strip of soft clouds that drifts for ever. macOS moves the finished picture by itself at a low
/// frame rate, so the app does no work for it. It stands still when Reduce Motion is on.
final class CloudStrip: NSView {
    enum Look { case day, night, white }
    private let strip = CALayer()
    private let look: Look
    private let height, cloud, speed: CGFloat
    private let seed: UInt64
    private let length: CGFloat = 1600        // the picture repeats after this many points

    init(look: Look, height: CGFloat, cloud: CGFloat, speed: CGFloat, seed: UInt64) {
        (self.look, self.height, self.cloud, self.speed, self.seed) = (look, height, cloud, speed, seed)
        super.init(frame: .zero)
        layer = CALayer()
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.addSublayer(strip)
        strip.anchorPoint = .zero
        let picture = draw()
        for i in 0..<4 {                      // enough for a 4800-point-wide screen
            let tile = CALayer()
            tile.contents = picture
            tile.frame = CGRect(x: CGFloat(i) * length, y: 0, width: length, height: height)
            strip.addSublayer(tile)
        }
    }
    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        strip.position = CGPoint(x: 0, y: bounds.height - height)      // hangs from the top
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        strip.removeAnimation(forKey: "drift")
        guard window != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let drift = CABasicAnimation(keyPath: "transform.translation.x")
        drift.fromValue = -length
        drift.toValue = 0
        drift.duration = CFTimeInterval(length / speed)
        drift.repeatCount = .infinity
        drift.isRemovedOnCompletion = false
        drift.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 20, preferred: 15)
        strip.add(drift, forKey: "drift")
    }

    /// Soft overlapping puffs: a darker underside first, then the bright top. Clouds that cross the
    /// end are drawn at both ends, so the repeat doesn't show.
    private func draw() -> CGImage? {
        let scale: CGFloat = 2
        guard let context = CGContext(data: nil, width: Int(length * scale), height: Int(height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: scale, y: scale)
        let under: [CGFloat], top: [CGFloat], full: CGFloat
        switch look {
        case .day: (under, top, full) = ([0.62, 0.79, 0.95], [1, 1, 1], 0.9)
        case .night: (under, top, full) = ([0.20, 0.25, 0.44], [0.42, 0.48, 0.68], 0.45)
        case .white: (under, top, full) = ([1, 1, 1], [1, 1, 1], 0.6)
        }
        var place = Dice(state: seed)
        let count = max(3, Int(length / (cloud * 1.5)))
        for n in 0..<count {
            let width = cloud * place.roll(0.7, 1.15)
            let x = (CGFloat(n) + place.roll(0.2, 0.8)) * length / CGFloat(count)
            let y = height * place.roll(0.25, 0.8)
            for shift in [-length, 0, length] {
                for pass in 0..<2 {
                    var dice = Dice(state: seed &+ UInt64(n) &* 97)
                    for i in 0..<16 {
                        let along = CGFloat(i) / 15 * 2 - 1
                        let bulk = 1 - along * along * 0.55
                        let radius = width * dice.roll(0.10, 0.17) * bulk
                        let lift = dice.roll(0, 0.13) * width * bulk
                        puff(context, x: x + shift + along * width * 0.42, y: y + lift - (pass == 0 ? radius * 0.38 : 0), radius: radius,
                             color: pass == 0 ? under : top, strength: full * (pass == 0 ? 0.6 : 0.8))
                    }
                }
            }
        }
        return context.makeImage()
    }

    private func puff(_ context: CGContext, x: CGFloat, y: CGFloat, radius: CGFloat, color: [CGFloat], strength: CGFloat) {
        let parts = [1, 0.75, 0.22, 0].flatMap { color + [strength * $0] }
        guard let fade = CGGradient(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colorComponents: parts,
                                    locations: [0, 0.45, 0.78, 1], count: 4) else { return }
        context.saveGState()
        context.translateBy(x: x, y: y)
        context.scaleBy(x: 1, y: 0.8)
        context.drawRadialGradient(fade, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: radius, options: [])
        context.restoreGState()
    }
}

/// The same clouds for SwiftUI.
struct CloudDrift: NSViewRepresentable {
    let look: CloudStrip.Look
    let height, cloud, speed: CGFloat
    let seed: UInt64

    func makeNSView(context: Context) -> CloudHolder { CloudHolder() }
    func updateNSView(_ view: CloudHolder, context: Context) {
        guard view.look != look else { return }      // drawing the clouds is the only costly part
        view.look = look
        view.subviews.forEach { $0.removeFromSuperview() }
        let strip = CloudStrip(look: look, height: height, cloud: cloud, speed: speed, seed: seed)
        strip.frame = view.bounds
        strip.autoresizingMask = [.width, .height]
        view.addSubview(strip)
    }

    final class CloudHolder: NSView {
        var look: CloudStrip.Look?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

private struct Scenery {
    let size: CGSize
    let night: Bool

    private var w: CGFloat { size.width }
    private var h: CGFloat { size.height }
    private var range: CGFloat { min(h * 0.42, w * 0.40) }   // height of the tallest mountains

    private func shade(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }

    /// The mountains, with mist and low clouds in the valleys.
    func land(_ context: GraphicsContext) {
        guard w > 1, h > 1 else { return }
        mountains(context, peaks: [(-0.06, 0.66), (0.13, 0.88), (0.29, 0.66), (0.47, 1.0), (0.66, 0.70), (0.83, 0.93), (1.06, 0.7)],
                  valley: 0.50, seed: 3, snow: true,
                  top: night ? shade(0.27, 0.33, 0.52) : shade(0.44, 0.60, 0.80),
                  bottom: night ? shade(0.20, 0.25, 0.42) : shade(0.66, 0.79, 0.92))
        mist(context, height: 0.55)
        cloud(context, x: 0.22, y: 1 - range * 0.44 / h, width: 300, seed: 61, strength: 0.7)
        cloud(context, x: 0.74, y: 1 - range * 0.40 / h, width: 340, seed: 71, strength: 0.7)
        mountains(context, peaks: [(-0.03, 0.46), (0.20, 0.30), (0.36, 0.44), (0.58, 0.27), (0.76, 0.42), (1.03, 0.5)],
                  valley: 0.19, seed: 9, snow: false,
                  top: night ? shade(0.13, 0.18, 0.33) : shade(0.28, 0.47, 0.68),
                  bottom: night ? shade(0.11, 0.15, 0.28) : shade(0.42, 0.61, 0.78))
        mist(context, height: 0.26)
        mountains(context, peaks: [(0.0, 0.16), (0.24, 0.24), (0.50, 0.13), (0.70, 0.17), (0.92, 0.25), (1.05, 0.2)],
                  valley: 0.09, seed: 17, snow: false,
                  top: night ? shade(0.06, 0.09, 0.19) : shade(0.15, 0.34, 0.50),
                  bottom: night ? shade(0.04, 0.06, 0.14) : shade(0.12, 0.28, 0.42))
    }

    func sky(_ context: GraphicsContext) {
        guard w > 1, h > 1 else { return }
        let colours = night
            ? [shade(0.04, 0.06, 0.17), shade(0.10, 0.15, 0.34), shade(0.26, 0.28, 0.50), shade(0.52, 0.40, 0.55)]
            : [shade(0.40, 0.69, 0.96), shade(0.56, 0.80, 0.98), shade(0.77, 0.90, 1.0), shade(0.93, 0.97, 1.0)]
        context.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .linearGradient(Gradient(colors: colours), startPoint: .zero, endPoint: CGPoint(x: 0, y: h * 0.85)))
        if night {
            var dice = Dice(state: 77)
            for _ in 0..<Int(min(260, w * h / 5000)) {
                let r = dice.roll(0.4, 1.1), y = dice.roll()
                let dot = CGRect(x: dice.roll() * w, y: y * h * 0.6, width: r * 2, height: r * 2)
                context.fill(Path(ellipseIn: dot), with: .color(.white.opacity(Double((1 - y) * dice.roll(0.3, 0.9)))))
            }
        }
        // Sun or moon glow
        let light = CGPoint(x: w * 0.64, y: h * 0.055)
        glow(context, at: light, radius: night ? 60 : 130, color: night ? shade(0.75, 0.82, 1) : .white, strength: night ? 0.18 : 0.3)
        glow(context, at: light, radius: night ? 130 : 280, color: night ? shade(0.75, 0.82, 1) : .white, strength: night ? 0.16 : 0.35)
        if night {
            context.fill(Path(ellipseIn: CGRect(x: light.x - 11, y: light.y - 11, width: 22, height: 22)), with: .color(shade(0.93, 0.95, 1)))
        }
    }

    private func glow(_ context: GraphicsContext, at p: CGPoint, radius: CGFloat, squash: CGFloat = 1, color: Color, strength: Double) {
        var layer = context
        layer.translateBy(x: p.x, y: p.y)
        layer.scaleBy(x: 1, y: squash)
        let fade = Gradient(stops: [.init(color: color.opacity(strength), location: 0),
                                    .init(color: color.opacity(strength * 0.75), location: 0.45),
                                    .init(color: color.opacity(strength * 0.22), location: 0.78),
                                    .init(color: color.opacity(0), location: 1)])
        layer.fill(Path(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2)),
                   with: .radialGradient(fade, center: .zero, startRadius: 0, endRadius: radius))
    }

    /// Soft overlapping puffs: a pale blue underside first, then white on top.
    private func cloud(_ context: GraphicsContext, x: CGFloat, y: CGFloat, width: CGFloat, seed: UInt64, strength: Double) {
        let width = width * min(1.5, max(0.8, w / 820))
        let under = night ? shade(0.20, 0.25, 0.44) : shade(0.62, 0.79, 0.95)
        let top = night ? shade(0.42, 0.48, 0.68) : Color.white
        let full = night ? 0.45 : 0.9
        for pass in 0..<2 {
            var dice = Dice(state: seed)
            for i in 0..<16 {
                let along = CGFloat(i) / 15 * 2 - 1                      // -1 ... 1 across the cloud
                let bulk = 1 - along * along * 0.55                      // tallest in the middle
                let radius = width * dice.roll(0.10, 0.17) * bulk
                let lift = dice.roll(0, 0.13) * width * bulk
                let centre = CGPoint(x: x * w + along * width * 0.42, y: y * h - lift + (pass == 0 ? radius * 0.38 : 0))
                glow(context, at: centre, radius: radius, squash: 0.8, color: pass == 0 ? under : top,
                     strength: full * strength * (pass == 0 ? 0.6 : 0.8))
            }
        }
    }

    private func mist(_ context: GraphicsContext, height: CGFloat) {
        let color = night ? shade(0.42, 0.42, 0.62) : Color.white
        let top = h - range * height
        context.fill(Path(CGRect(x: 0, y: top, width: w, height: h - top)),
                     with: .linearGradient(Gradient(colors: [color.opacity(0), color.opacity(night ? 0.3 : 0.65)]),
                                           startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: h)))
    }

    /// One range. Peaks are (x, height) from 0 to 1, with a rough ridge between them.
    private func mountains(_ context: GraphicsContext, peaks: [(CGFloat, CGFloat)], valley: CGFloat, seed: UInt64,
                           snow: Bool, top: Color, bottom: Color) {
        var dice = Dice(state: seed)
        func place(_ x: CGFloat, _ height: CGFloat) -> CGPoint { CGPoint(x: x * w, y: h - height * range) }

        var corners: [CGPoint] = []
        for (i, peak) in peaks.enumerated() {
            corners.append(place(peak.0, peak.1))
            if i + 1 < peaks.count {
                let next = peaks[i + 1]
                corners.append(place(peak.0 + (next.0 - peak.0) * dice.roll(0.42, 0.58), min(peak.1, next.1) * 0.35 + valley * 0.65))
            }
        }
        var ridge = corners
        for _ in 0..<4 { ridge = roughen(ridge, &dice) }

        var body = Path()
        body.addLines([CGPoint(x: ridge[0].x, y: h + 1)] + ridge + [CGPoint(x: ridge[ridge.count - 1].x, y: h + 1)])
        body.closeSubpath()
        let highest = peaks.map { $0.1 }.max() ?? 1
        context.fill(body, with: .linearGradient(Gradient(colors: [top, bottom]),
                                                 startPoint: CGPoint(x: 0, y: h - highest * range), endPoint: CGPoint(x: 0, y: h)))
        guard snow else { return }

        var inside = context
        inside.clip(to: body)
        // Snow down to a jagged line
        var cap = Path()
        cap.move(to: CGPoint(x: -50, y: 0))
        let teeth = max(40, Int(w / 9))
        for i in 0...teeth {
            let drop = i % 2 == 0 ? dice.roll(0.62, 0.72) : dice.roll(0.70, 0.80)
            cap.addLine(to: CGPoint(x: CGFloat(i) / CGFloat(teeth) * (w + 100) - 50, y: h - drop * range))
        }
        cap.addLine(to: CGPoint(x: w + 50, y: 0))
        cap.closeSubpath()
        inside.fill(cap, with: .color(night ? shade(0.66, 0.71, 0.88) : .white))
        // The side away from the light
        for i in stride(from: 0, to: corners.count, by: 2) {
            let peak = corners[i]
            let right = i + 1 < corners.count ? corners[i + 1].x : peak.x + 80
            var side = Path()
            side.addLines([CGPoint(x: peak.x, y: peak.y - 20), CGPoint(x: right, y: peak.y - 20), CGPoint(x: right, y: h),
                           CGPoint(x: peak.x + (right - peak.x) * 0.55, y: h),
                           CGPoint(x: peak.x + (right - peak.x) * 0.10, y: peak.y + (h - peak.y) * 0.42),
                           CGPoint(x: peak.x + (right - peak.x) * 0.22, y: peak.y + (h - peak.y) * 0.24)])
            side.closeSubpath()
            let dark = shade(0.10, 0.22, 0.45)      // fades out before the valley, so no edge shows there
            inside.fill(side, with: .linearGradient(Gradient(colors: [dark.opacity(night ? 0.42 : 0.28), dark.opacity(0)]),
                                                    startPoint: peak, endPoint: CGPoint(x: peak.x, y: corners[min(i + 1, corners.count - 1)].y)))
        }
    }

    private func roughen(_ line: [CGPoint], _ dice: inout Dice) -> [CGPoint] {
        var result: [CGPoint] = []
        for (a, b) in zip(line, line.dropFirst()) {
            let length = hypot(b.x - a.x, b.y - a.y)
            result.append(a)
            result.append(CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 + dice.roll(-0.09, 0.09) * length))
        }
        return result + [line[line.count - 1]]
    }
}

struct BoardView: View {
    @ObservedObject var board: Board

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: 1)   // keeps the list from scrolling up under the title bar
            if board.macOSReorders {
                Banner(text: "macOS is reordering your desktops by recent use, which mixes up your groups.",
                       button: "Keep Order Fixed") { board.app?.stopReordering() }
            }
            if !board.canSeeMissionControl {
                Banner(text: "To show your groups in Mission Control, turn on DeskGroups in Accessibility. If it's already on, remove it with − first.",
                       button: "Allow…") { board.app?.askForAccess() }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HeaderRow(board: board)
                    if let layout = board.layout {
                        ForEach(Array(layout.groups.indices), id: \.self) { index in
                            GroupCard(board: board, layout: layout, index: index)
                        }
                    } else {
                        Text("This macOS version doesn't let DeskGroups read your desktops.")
                    }
                    NewGroupDrop(board: board)
                    SettingsCard(board: board)
                }
                .padding(20)
                .padding(.bottom, 90)   // at the end of the list the mountains are in full view
                .frame(maxWidth: 1000)
                .frame(maxWidth: .infinity)
            }
        }
        .frame(minWidth: 640, minHeight: 460)
        .background(SkyScene().ignoresSafeArea())
        .sheet(isPresented: $board.showWelcome) { WelcomeView(board: board) }
    }
}

private struct Banner: View {
    let text: String
    let button: String
    let action: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.orange)
            Text(text).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(button, action: action)
        }
        .padding(12)
        .cloudCard(wash: .orange, strength: 0.16, edge: .orange.opacity(0.6), radius: 12)
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .frame(maxWidth: 1000)
        .frame(maxWidth: .infinity)
    }
}

private struct HeaderRow: View {
    @ObservedObject var board: Board
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Your desktops").font(.title.bold())
                Text(board.message.isEmpty
                     ? "Click a desktop to go there. Drag an app's icon to another desktop, or a whole desktop to another group."
                     : board.message)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundColor(Sky.onSky)
            Spacer()
            Button { board.app?.addGroup() } label: { Label("New Group", systemImage: "plus") }
        }
    }
}

private struct NewGroupDrop: View {
    @ObservedObject var board: Board
    @State private var targeted = false
    var body: some View {
        Label("Drop a desktop here to start a new group", systemImage: "plus.rectangle.on.rectangle")
            .foregroundColor(Sky.quiet)
            .frame(maxWidth: .infinity, minHeight: 52)
            .cloudCard(wash: .accentColor, strength: targeted ? 0.25 : 0, edge: .clear)
            .overlay(RoundedRectangle(cornerRadius: 16)
                .strokeBorder(targeted ? Color.accentColor : Color.secondary.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [6])))
            .contentShape(Rectangle())
            .onDrop(of: [.plainText], delegate: Catcher(board: board, targeted: $targeted, accepts: { item in
                if case .desktop = item { return true } else { return false }
            }, take: { item in
                guard case .desktop(let id) = item else { return false }
                board.app?.newGroup(with: id)
                return true
            }))
    }
}

private struct GroupCard: View {
    @ObservedObject var board: Board
    let layout: Layout
    let index: Int
    @State private var targeted = false
    @AppStorage(Prefs.iconSize) private var iconSize = Prefs.normalIcon

    private struct Place: Identifiable { let id: UInt64; let position: Int }
    private var tileWidth: CGFloat { max(128, iconSize * 3) }
    private var group: Group { layout.groups[index] }
    private var members: [Int] { layout.members(of: index) }
    private var isCurrent: Bool { layout.currentGroup == index }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            titleRow
            if members.isEmpty {
                Text("Empty. Drag a desktop here, or right-click a desktop and choose this group.")
                    .foregroundColor(Sky.quiet)
                    .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: tileWidth, maximum: tileWidth * 1.33), spacing: 12)], alignment: .leading, spacing: 12) {
                    ForEach(members.map { Place(id: layout.spaces[$0].id, position: $0) }) { place in
                        DesktopTile(board: board, layout: layout, position: place.position, group: index)
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                    }
                }
            }
        }
        .padding(16)
        .cloudCard(wash: groupColor(group.colour), strength: targeted ? 0.28 : (isCurrent ? 0.16 : 0.08),
                   edge: groupColor(group.colour).opacity(isCurrent ? 0.65 : 0.25), line: isCurrent ? 1.5 : 1)
        .onDrop(of: [.plainText], delegate: Catcher(board: board, targeted: $targeted, accepts: { item in
            guard case .desktop(let id) = item else { return false }
            return layout.index(of: id).map { layout.groupIndex(at: $0) } != index
        }, take: { item in
            guard case .desktop(let id) = item else { return false }
            return board.app?.moveDesktop(id, toGroup: index) ?? false
        }))
    }

    private var titleRow: some View {
        HStack(spacing: 10) {
            Circle().fill(groupColor(group.colour)).frame(width: 14, height: 14)
            NameField(name: group.name) { board.app?.rename(group: index, to: $0) }
            if index < 9 { Text("⌃⌥\(index + 1)").foregroundColor(Sky.quiet) }
            Spacer()
            if layout.runs(of: index).count > 1 {
                Label("Not side by side", systemImage: "arrow.left.arrow.right")
                    .font(.callout)
                    .foregroundColor(.orange)
                Button("Put Together") { board.app?.gather() }
                    .help("Bring these desktops next to each other.")
            }
            if layout.groups.count > 1 {
                Button { board.app?.shift(group: index, by: -1) } label: { Image(systemName: "chevron.left") }
                    .disabled(board.app?.canShift(group: index, by: -1) != true)
                    .help("Move all of this group's desktops to the left of the group before it")
                    .accessibilityLabel("Move \(group.name) left")
                Button { board.app?.shift(group: index, by: 1) } label: { Image(systemName: "chevron.right") }
                    .disabled(board.app?.canShift(group: index, by: 1) != true)
                    .help("Move all of this group's desktops to the right of the group after it")
                    .accessibilityLabel("Move \(group.name) right")
                Button { board.app?.remove(group: index) } label: { Image(systemName: "trash") }
                    .help("Remove this group. Its desktops join the group next to it.")
            }
            Button("Go") { board.app?.open(group: index) }
                .disabled(isCurrent || members.isEmpty)
        }
    }

}

private struct NameField: View {
    let name: String
    let save: (String) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("Group name", text: $text)
            .textFieldStyle(.plain)
            .font(.headline)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(focused ? 0.14 : 0.07)))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(focused ? Color.accentColor : .white.opacity(0.14), lineWidth: 1))
            .frame(width: 180)
            .focused($focused)
            .onAppear { text = name }
            .onChange(of: name) { _, new in text = new }
            .onChange(of: focused) { _, on in if !on { commit() } }
            .onSubmit { commit() }
    }

    private func commit() {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty { text = name } else if clean != name { save(clean) }
    }
}

private struct DesktopTile: View {
    @ObservedObject var board: Board
    let layout: Layout
    let position: Int
    let group: Int
    @State private var targeted = false
    @State private var chosen: WindowItem?
    @AppStorage(Prefs.iconSize) private var iconSize = Prefs.normalIcon
    @AppStorage(Prefs.ontoFullScreen) private var ontoFullScreen = false

    private var space: Space { layout.spaces[position] }
    private var isCurrent: Bool { space.id == layout.currentID }
    private var number: Int { layout.desktopNumber(at: position) }
    private var windows: [WindowItem] {
        let all = board.windows[space.id] ?? []
        guard !space.isDesktop else { return all }
        // A full-screen app may have extra strips and bars; show each app once.
        return all.enumerated().filter { i, w in !all[..<i].contains { $0.app == w.app } }.map { $0.element }
    }
    private var title: String { space.isDesktop ? "Desktop \(number)" : (windows.first?.app.name ?? "Full screen") }

    var body: some View {
        tile.contextMenu {
            Button("Go to this desktop") { board.app?.go(to: space.id) }
            Menu("Put this desktop in") {
                ForEach(Array(layout.groups.indices), id: \.self) { other in
                    Button(layout.groups[other].name) { _ = board.app?.moveDesktop(space.id, toGroup: other) }
                        .disabled(other == group)
                }
            }
            Button("Put this desktop in a new group") { board.app?.newGroup(with: space.id) }
            if layout.members(of: group).first != position {
                Button("New group from here on") { board.app?.splitGroup(at: space.id) }
            }
            if space.isDesktop && !windows.isEmpty {
                Divider()
                ForEach(windows) { w in moveMenu(w) }
                ForEach(windows.filter { $0.allHere && $0.number == 1 }) { w in
                    Menu("Move all \(w.app.name) windows to") {
                        destinations { board.app?.moveApp(w.app.id, from: space.id, to: $0) }
                    }
                }
            }
        }
        .onDrag { board.startDrag(.desktop(space.id)) } preview: { DragLabel(icons: windows.map { $0.app.icon }, text: title) }
        .onDrop(of: [.plainText], delegate: Catcher(board: board, targeted: $targeted, accepts: accepts, take: receive))
        .scaleEffect(targeted ? 1.05 : 1)
        .opacity(dimmed ? 0.4 : 1)
    }

    private func accepts(_ item: Dragged) -> Bool {
        switch item {
        case .desktop(let id): return layout.index(of: id).map { layout.groupIndex(at: $0) } != group
        case .window(let id): return (space.isDesktop || ontoFullScreen) && !windows.contains { $0.id == id }
        }
    }

    /// While you drag an app, desktops that can't take it fade back. While you drag a desktop, it does.
    private var dimmed: Bool {
        switch board.dragged {
        case .window: return !space.isDesktop && !ontoFullScreen
        case .desktop(let id): return id == space.id
        case nil: return false
        }
    }

    private func moveMenu(_ w: WindowItem) -> some View {
        Menu("Move \(w.label) to") { destinations { board.app?.moveWindow(w.id, to: $0) } }
    }

    /// A button for every other ordinary desktop, with its group.
    private func destinations(_ move: @escaping (UInt64) -> Void) -> some View {
        ForEach(layout.spaces.indices.filter { layout.spaces[$0].isDesktop && $0 != position }, id: \.self) { other in
            Button("\(layout.groups[layout.groupIndex(at: other)].name): Desktop \(layout.desktopNumber(at: other))") {
                chosen = nil
                move(layout.spaces[other].id)
            }
        }
    }

    private func movePopover(_ w: WindowItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Move this window to").font(.headline)
            Text(w.label).foregroundColor(.secondary).lineLimit(2).frame(maxWidth: 260, alignment: .leading)
            destinations { board.app?.moveWindow(w.id, to: $0) }
        }
        .padding(14)
    }

    /// A desktop joins this group; a window moves here.
    private func receive(_ item: Dragged) -> Bool {
        board.app?.log("dropped \(item) on \(title)")
        switch item {
        case .desktop(let id): return board.app?.moveDesktop(id, toGroup: group) ?? false
        case .window(let id): board.app?.moveWindow(id, to: space.id); return true
        }
    }

    private var tile: some View {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(isCurrent ? groupColor(layout.groups[group].colour).opacity(0.28) : Sky.glassTile)
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(isCurrent || targeted ? groupColor(layout.groups[group].colour).opacity(targeted ? 1 : 0.75) : Color.white.opacity(0.16), lineWidth: targeted ? 3 : (isCurrent ? 1.5 : 1))
                    icons
                }
                .frame(height: max(78, iconSize + 38))
                HStack(spacing: 4) {
                    if !space.isDesktop { Image(systemName: "arrow.up.left.and.arrow.down.right").font(.caption2) }
                    Text(title).font(.caption).lineLimit(1)
                }
                .foregroundColor(isCurrent ? .primary : Sky.quiet)
            }
            .contentShape(Rectangle())
            .onTapGesture { board.app?.go(to: space.id) }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(title)
            .accessibilityAction { board.app?.go(to: space.id) }
            .help(windows.isEmpty ? title : windows.map { $0.label }.joined(separator: "\n"))
    }

    /// As many icons as fit at the chosen size; the rest are behind a "+2".
    private var icons: some View {
        ViewThatFits(in: .horizontal) {
            ForEach([4, 3, 2, 1], id: \.self) { iconRow($0) }
        }
        .padding(.horizontal, 6)
        .popover(item: $chosen) { w in movePopover(w) }
    }

    private func iconRow(_ count: Int) -> some View {
        HStack(spacing: 4) {
            ForEach(Array(windows.prefix(count))) { w in
                if space.isDesktop {
                    AppIcon(image: w.app.icon, size: iconSize, lifted: board.dragged == .window(w.id))
                        .onTapGesture {
                            board.app?.log("chose \(w.app.name) on \(title)")
                            chosen = w
                        }
                        .onDrag { board.startDrag(.window(w.id)) } preview: { DragLabel(icons: [w.app.icon], text: w.app.name) }
                        .help("Drag to another desktop, or click: \(w.label)")
                        .transition(.scale(scale: 0.2).combined(with: .opacity))
                } else {
                    Image(nsImage: w.app.icon).resizable().frame(width: iconSize, height: iconSize)
                }
            }
            if windows.count > count {
                Menu("+\(windows.count - count)") {
                    ForEach(Array(windows.dropFirst(count))) { w in
                        if space.isDesktop { moveMenu(w) } else { Text(w.app.name) }
                    }
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .font(.caption2)
            }
        }
    }
}

/// An app you can pick up: it grows a little under the pointer and leaves a faint copy while dragged.
private struct AppIcon: View {
    let image: NSImage
    let size: CGFloat
    let lifted: Bool
    @State private var hovering = false

    var body: some View {
        Image(nsImage: image).resizable().frame(width: size, height: size)
            .scaleEffect(lifted ? 0.85 : (hovering ? 1.12 : 1))
            .opacity(lifted ? 0.3 : 1)
            .shadow(color: .black.opacity(hovering && !lifted ? 0.35 : 0), radius: 5, y: 3)
            .contentShape(Rectangle())
            .onHover { on in withAnimation(.spring(duration: 0.25)) { hovering = on } }
    }
}

/// What follows the pointer during a drag.
private struct DragLabel: View {
    let icons: [NSImage]
    let text: String

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 4) {
                if icons.isEmpty { Image(systemName: "macwindow").font(.system(size: 30)) }
                ForEach(Array(icons.prefix(3).enumerated()), id: \.offset) { Image(nsImage: $0.element).resizable().frame(width: 44, height: 44) }
            }
            Text(text.count > 24 ? text.prefix(23) + "…" : text).font(.caption.bold()).fixedSize()
        }
        .foregroundColor(Sky.onSky)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Sky.card.opacity(0.85)))
    }
}

private struct SettingsCard: View {
    @ObservedObject var board: Board
    @AppStorage("showLog") private var showLog = false
    @AppStorage(Prefs.iconSize) private var iconSize = Prefs.normalIcon
    @AppStorage(Prefs.ontoFullScreen) private var ontoFullScreen = false

    @ViewBuilder private var guardList: some View {
        Text("Bring me back when pulled into another group by").font(.subheadline)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(board.guarded) { app in
                HStack(spacing: 6) {
                    Image(nsImage: app.icon).resizable().frame(width: 18, height: 18)
                    Text(app.name).lineLimit(1)
                    Spacer(minLength: 0)
                    Button { board.app?.setGuard(app.id, on: false) } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .foregroundColor(Sky.quiet)
                        .help("Stop bringing me back for \(app.name)")
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.12)))
            }
            Menu("Add an open app") {
                ForEach(candidates) { app in
                    Button(app.name) { board.app?.setGuard(app.id, on: true) }
                }
            }
            .frame(maxWidth: 170)
        }
    }

    private var candidates: [AppInfo] {
        board.running.filter { app in !board.guarded.contains(app) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: Binding(get: { board.locked }, set: { board.app?.setLocked($0) })) {
                Text("Lock groups").font(.headline)
                Text("When an app opens in another group and pulls you there, you are brought back. Your own swipes, clicks and shortcuts always go where you want.")
                    .foregroundColor(Sky.quiet)
            }
            if !board.locked { guardList }
            Divider()
            HStack(spacing: 10) {
                Text("App icon size")
                Image(systemName: "app").font(.system(size: 10)).foregroundColor(Sky.quiet)
                Slider(value: $iconSize, in: Prefs.iconRange).frame(maxWidth: 240)
                    .accessibilityLabel("App icon size")
                Image(systemName: "app").font(.system(size: 20)).foregroundColor(Sky.quiet)
                Button("Reset") { iconSize = Prefs.normalIcon }.disabled(iconSize == Prefs.normalIcon)
            }
            Toggle(isOn: $ontoFullScreen) {
                Text("Allow dropping apps on full-screen apps")
                Text("macOS can't put an app inside a full-screen one, so the full-screen app leaves full screen and both share a desktop.")
                    .foregroundColor(Sky.quiet)
            }
            Divider()
            Toggle("Open DeskGroups when I log in", isOn: Binding(
                get: { board.openAtLogin },
                set: { _ in board.app?.toggleLogin() }))
            Text("⌃⌥1–9 go to a group    ⌃⌥← → move inside the group    ⌃⌥B go back")
                .font(.callout)
                .foregroundColor(Sky.quiet)
            DisclosureGroup("Recent activity", isExpanded: $showLog) {
                Text(board.log)
                    .font(.system(size: 10, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Text(AppDelegate.versionText)
                    .font(.caption)
                    .foregroundColor(Sky.quiet)
                Spacer()
                Button("Copy Log") { board.app?.copyLog() }
                Button("Welcome Guide") { board.app?.showWelcome() }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cloudCard()
    }
}
