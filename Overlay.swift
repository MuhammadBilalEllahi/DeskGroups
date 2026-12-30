import AppKit
import ApplicationServices
import SwiftUI

/// One group's outline over the row of desktops in Mission Control.
struct OverlayBox: Identifiable, Equatable {
    let id: Int
    let colour: Int      // the group's own colour
    let group: Int       // its id
    let name: String
    let rect: CGRect
    let isCurrent: Bool
    let labelBelow: Bool   // the row is small, so the name goes under it
    var isStray = false    // a desktop away from the rest of its group: a dot, never a second outline
    var isTarget = false   // letting go now puts the desktop here
}

final class OverlayModel: ObservableObject {
    @Published var boxes: [OverlayBox] = []
}

struct OverlayView: View {
    @ObservedObject var model: OverlayModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(model.boxes.filter { $0.isStray }) { box in
                Circle().fill(groupColor(box.colour)).overlay(Circle().stroke(.white, lineWidth: 1.5))
                    .frame(width: 12, height: 12)
                    .position(x: box.rect.midX, y: box.labelBelow ? box.rect.maxY : max(11, box.rect.minY))
            }
            ForEach(model.boxes.filter { !$0.isStray }) { box in
                RoundedRectangle(cornerRadius: 12)
                    .fill(LinearGradient(colors: groupSky(box.colour).map { Color(nsColor: $0) }, startPoint: .topLeading, endPoint: .bottomTrailing).opacity(0.2))
                    .overlay(CloudDrift(look: .white, height: 170, cloud: 130, speed: 10, seed: UInt64(box.colour) + 41)
                        .opacity(0.3)       // faint, so the desktops underneath stay clear
                        .clipShape(RoundedRectangle(cornerRadius: 12)))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(groupColor(box.colour), lineWidth: box.isTarget ? 5 : box.isCurrent ? 3 : 1.5))
                    .frame(width: box.rect.width, height: box.rect.height)
                    .position(x: box.rect.midX, y: box.rect.midY)
                Text(box.name)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(LinearGradient(colors: groupSky(box.colour).prefix(2).reversed().map { Color(nsColor: $0) }, startPoint: .top, endPoint: .bottom)))
                    .position(x: box.rect.midX, y: box.labelBelow ? box.rect.maxY + 13 : max(11, box.rect.minY))
            }
        }
        .ignoresSafeArea()
    }
}

/// Outlines the groups while Mission Control is open. From macOS 27 the WindowManager
/// process draws it; before that, the Dock did.
final class MissionControlOverlay: NSObject {
    private let model = OverlayModel()
    private let layout: () -> Layout?
    private let log: (String) -> Void
    private var window: NSWindow?
    private var open = false
    var isOpen: Bool { open }
    private(set) var closedAt: TimeInterval = 0
    private var lastCount = -1
    private var doubted = false
    private var lastFrames: [CGRect] = []
    private var held = 0

    /// Told which desktop was dropped, where, and how the row was before the drag.
    private let dropped: (_ key: String, _ target: Drop, _ order: [String]) -> Void

    init(layout: @escaping () -> Layout?, dropped: @escaping (String, Drop, [String]) -> Void, log: @escaping (String) -> Void) {
        self.layout = layout
        self.dropped = dropped
        self.log = log
        super.init()
        watch()
    }

    /// Looks every quarter second, and quickly while it is open because the row grows and moves.
    private func watch() {
        let display = AXIsProcessTrusted() ? missionControl() : nil
        if let display = display {
            if !open { show() }
            update(display)
        } else if open {
            hide()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + (open ? 1.0 / 60 : 0.2)) { [weak self] in self?.watch() }
    }

    private func show() {
        open = true
        lastCount = -1
        doubted = false
        held = 0
        lastFrames = []
        guard let screen = NSScreen.screens.first else { return }
        if window == nil {
            let w = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            w.isReleasedWhenClosed = false
            w.isOpaque = false
            w.backgroundColor = .clear
            w.hasShadow = false
            w.ignoresMouseEvents = true          // clicks go through to Mission Control
            w.isExcludedFromWindowsMenu = true
            w.animationBehavior = .none
            w.level = .screenSaver
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            w.contentView = NSHostingView(rootView: OverlayView(model: model))
            window = w
        }
        window?.setFrame(screen.frame, display: true)
        window?.orderFrontRegardless()
    }

    private func hide() {
        open = false
        closedAt = ProcessInfo.processInfo.systemUptime
        model.boxes = []
        if let g = grab, g.moved { finish(g) }
        grab = nil
        wasDown = false
        window?.orderOut(nil)
    }

    private func update(_ display: AXUIElement) {
        guard let screen = NSScreen.screens.first?.frame.size else { return }
        followPointer()
        if let g = grab, g.moved { showTargets(g); return }     // the outlines stay as they were when you picked it up
        let main = CGRect(origin: .zero, size: screen)
        // The thumbnails themselves are exact, also halfway through the animation. While macOS
        // shows only names there are none, so ask WindowManager and check its answer.
        let drawn = alike(thumbnails(on: main))
        let expected = layout()?.spaces.count ?? 0
        let reported = drawn.count == expected ? [] : spaceFrames(display)
        let told = drawn.count == expected ? drawn : reported
        // The pictures are where they are drawn; only what macOS tells needs checking.
        let frames = drawn.count == expected ? drawn : Row.fit(told, screen: main, list: listFrame(display)) ?? []
        if frames.isEmpty && !doubted && held == 19 {
            doubted = true
            let show = { (r: [CGRect]) in r.map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))x\(Int($0.height))" }.joined(separator: " | ") }
            log("Mission Control: the row isn't where expected. Screen \(Int(main.width))x\(Int(main.height)), \(expected) desktops\n  drawn: \(show(drawn))\n  told: \(show(reported))")
        }
        // Mid-drag macOS gives half answers for a moment; keep the last good outline meanwhile.
        if frames.count != expected, held < 20 { held += 1; return }
        held = 0
        lastFrames = frames
        let boxes = makeBoxes(frames)
        if boxes != model.boxes { model.boxes = boxes }
        if frames.count != lastCount {
            lastCount = frames.count
            log("Mission Control: \(frames.count) places, \(boxes.count) groups outlined" + (frames.first.map { ", first at \(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))x\(Int($0.height))" } ?? ""))
            if frames.isEmpty { log("  it shows: " + outline(display, depth: 0)) }
        }
    }

    private func makeBoxes(_ frames: [CGRect]) -> [OverlayBox] {
        guard let l = layout(), l.spaces.count == frames.count, let first = frames.first else { return [] }
        // Until the pointer reaches the top, macOS shows only names, close together.
        let small = zip(frames, frames.dropFirst()).contains { $1.minX < $0.maxX - 10 }
        let edges = small ? Row.edges(frames.map { $0.midX }, desktops: l.spaces.map { $0.isDesktop }) : []
        var boxes: [OverlayBox] = []
        for group in l.groups.indices {
            let runs = l.runs(of: group)
            let longest = runs.map { $0.count }.max() ?? 0
            let home = runs.first { $0.count == longest }
            for run in runs {
                let a = run.lowerBound, b = run.upperBound
                // The usual top and height, because macOS enlarges the desktop under the pointer.
                let usual = frames.sorted { $0.height < $1.height }[frames.count / 2]
                var rect = CGRect(x: frames[a].minX, y: usual.minY, width: frames[b].maxX - frames[a].minX, height: usual.height).insetBy(dx: 4, dy: 2)
                if small {
                    rect = CGRect(x: edges[a] + 3, y: first.maxY - 27, width: edges[b + 1] - edges[a] - 6, height: 31)
                }
                if let size = window?.frame.size { rect = Row.visible(rect, on: CGRect(origin: .zero, size: size)) }
                boxes.append(OverlayBox(id: a, colour: l.groups[group].colour, group: l.groups[group].id, name: l.groups[group].name, rect: rect,
                                        isCurrent: l.currentGroup == group, labelBelow: small, isStray: run != home))
            }
        }
        return boxes
    }

    // MARK: Dragging desktops in Mission Control

    struct Grab {
        let key: String
        let start: CGPoint
        let order: [String]
        let boxes: [OverlayBox]
        let newColour: Int     // for the group you would make
        let isAlone: Bool      // the only one in its group, so it already is a group of its own
        var moved = false
        var target = Drop.elsewhere
        var released: TimeInterval?
    }
    /// The desktop picked up by the drag in progress, or by one that has just ended.
    private var grab: Grab?
    private var wasDown = false
    var isDragging: Bool { grab?.moved == true }

    private var pointer: CGPoint {
        let p = NSEvent.mouseLocation
        return CGPoint(x: p.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - p.y)
    }

    private func followPointer() {
        let down = NSEvent.pressedMouseButtons & 1 != 0
        let now = ProcessInfo.processInfo.systemUptime
        let p = pointer
        if down && !wasDown {
            if let g = grab, g.moved { finish(g) }
            grab = nil
            if let l = layout(), l.spaces.count == lastFrames.count,
               let i = lastFrames.indices.filter({ lastFrames[$0].contains(p) }).min(by: { abs(lastFrames[$0].midX - p.x) < abs(lastFrames[$1].midX - p.x) }) {
                grab = Grab(key: l.spaces[i].key, start: p, order: l.spaces.map { $0.key },
                            boxes: model.boxes, newColour: l.groups.map { $0.id }.max() ?? 0,
                            isAlone: l.members(of: l.groupIndex(at: i)).count == 1)
            }
        }
        if down, var g = grab, g.released == nil {
            if hypot(p.x - g.start.x, p.y - g.start.y) > 10 { g.moved = true }
            g.target = Drop.at(p, outlines: g.boxes.filter { !$0.isStray }.map { ($0.group, $0.rect) })
            grab = g
        } else if !down, let g = grab {
            // macOS needs a moment after you let go before the new order is final.
            if !g.moved { grab = nil }
            else if g.released == nil { grab?.released = now }
            else if now - (g.released ?? now) > 0.6 { finish(g) }
        }
        wasDown = down
    }

    private func finish(_ g: Grab) {
        grab = nil
        dropped(g.key, g.target, g.order)
    }

    /// While you drag, the outline you would drop on is thicker, and an extra one appears at the end for a new group.
    private func showTargets(_ g: Grab) {
        var boxes = g.boxes
        for i in boxes.indices where !boxes[i].isStray { boxes[i].isTarget = g.target == .group(boxes[i].group) }
        let outlines = boxes.filter { !$0.isStray }
        if g.target == .new, !g.isAlone, let first = outlines.min(by: { $0.rect.minX < $1.rect.minX }), let last = outlines.max(by: { $0.rect.maxX < $1.rect.maxX }) {
            let atLeft = pointer.x < first.rect.minX
            let end = atLeft ? first.rect : last.rect
            let width = NSScreen.screens.first?.frame.width ?? 0       // a full row leaves little room at the ends
            let rect = CGRect(x: atLeft ? max(4, end.minX - 128) : min(width - 124, end.maxX + 8), y: end.minY, width: 120, height: end.height)
            boxes.append(OverlayBox(id: -1, colour: g.newColour, group: 0, name: "New group", rect: rect, isCurrent: false,
                                    labelBelow: end.height < 40, isTarget: true))
        }
        if boxes != model.boxes { model.boxes = boxes }
    }

    /// Desktops from nearest to furthest from the pointer.
    func nearest(in row: [String]) -> [String] {
        guard open, lastFrames.count == row.count else { return [] }
        let x = NSEvent.mouseLocation.x
        return row.indices.sorted { abs(lastFrames[$0].midX - x) < abs(lastFrames[$1].midX - x) }.map { row[$0] }
    }

    // MARK: Reading Mission Control

    private func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var result: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &result) == .success ? result : nil
    }

    private func children(_ element: AXUIElement) -> [AXUIElement] {
        value(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }

    private func identifier(_ element: AXUIElement) -> String { value(element, "AXIdentifier") as? String ?? "" }

    private func frame(_ element: AXUIElement) -> CGRect? {
        guard let p = value(element, kAXPositionAttribute), let s = value(element, kAXSizeAttribute),
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &point), AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: point, size: size)
    }

    /// Mission Control on the main display, or nil when it is closed.
    private func missionControl() -> AXUIElement? {
        for id in ["com.apple.WindowManager", "com.apple.dock"] {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: id) {
                let root = AXUIElementCreateApplication(app.processIdentifier)
                var displays: [AXUIElement] = []
                for child in children(root) {
                    let name = identifier(child)
                    if name == "mc.display" { displays.append(child) }
                    else if name == "mc" { displays += children(child).filter { identifier($0) == "mc.display" } }
                }
                // With several displays, take the one whose row matches the main display's desktops.
                let wanted = layout()?.spaces.count ?? 0
                let matching = displays.filter { display in
                    guard let list = find("mc.spaces.list", in: display, depth: 0) else { return false }
                    return displays.count == 1 || (children(list).count == wanted && isOnMain(list))
                }
                if let main = matching.first { return main }
            }
        }
        return nil
    }

    private func isOnMain(_ list: AXUIElement) -> Bool {
        guard let size = NSScreen.screens.first?.frame.size else { return false }
        let frames = children(list).compactMap { frame($0) }
        return Row.fit(frames, screen: CGRect(origin: .zero, size: size), list: frame(list)) != nil
    }

    /// Where macOS says each desktop is, left to right.
    private func spaceFrames(_ display: AXUIElement) -> [CGRect] {
        guard let list = find("mc.spaces.list", in: display, depth: 0) else { return [] }
        return children(list).compactMap { frame($0) }.sorted { $0.minX < $1.minX }
    }

    private func listFrame(_ display: AXUIElement) -> CGRect? {
        find("mc.spaces.list", in: display, depth: 0).flatMap { frame($0) }
    }

    /// The pictures of the desktops as they are on screen right now.
    private func thumbnails(on screen: CGRect) -> [CGRect] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { w in
            guard (w[kCGWindowLayer as String] as? NSNumber)?.intValue == 15,
                  let b = w[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: b),
                  rect.midX > screen.minX, rect.midX < screen.maxX, rect.maxY < screen.height / 2 else { return nil }
            return rect
        }.sorted { $0.minX < $1.minX }
    }

    /// Leaves out other small things drawn in the same place, such as a close button.
    private func alike(_ rects: [CGRect]) -> [CGRect] {
        let groups = rects.map { r in rects.filter { abs($0.width - r.width) < 6 && abs($0.height - r.height) < 6 } }
        return groups.max { $0.count < $1.count } ?? []
    }

    private func find(_ name: String, in element: AXUIElement, depth: Int) -> AXUIElement? {
        for child in children(element) {
            let id = identifier(child)
            if id == name { return child }
            if depth < 4, id.hasPrefix("mc."), let found = find(name, in: child, depth: depth + 1) { return found }
        }
        return nil
    }

    /// What Mission Control contains, for the log when the row isn't found.
    private func outline(_ element: AXUIElement, depth: Int) -> String {
        children(element).filter { !identifier($0).contains(".space.") }.prefix(8).map { child in
            let role = (value(child, kAXRoleAttribute) as? String ?? "?").replacingOccurrences(of: "AX", with: "")
            let inside = depth < 3 ? outline(child, depth: depth + 1) : ""
            return "\(role):\(identifier(child))" + (inside.isEmpty ? "" : "(\(inside))")
        }.joined(separator: " ")
    }
}

/// macOS normally pushes windows down from under the menu bar. This one belongs there.
private final class RibbonWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Colours the strip behind the menu bar, and beside the notch in full screen, with your group's colour.
final class GroupRibbon {
    private var window: NSWindow?
    private let sky = CAGradientLayer()
    private var shown: Int?

    func show(group: Int?, fullScreen: Bool) {
        // Without a notch, a full-screen app uses the whole height, so there is no strip to colour.
        guard let group = group, let screen = NSScreen.screens.first,
              !fullScreen || screen.safeAreaInsets.top > 0 else { window?.orderOut(nil); return }
        let bar = max(screen.safeAreaInsets.top, fullScreen ? 0 : screen.frame.maxY - screen.visibleFrame.maxY)
        let height = bar > 0 ? bar : NSStatusBar.system.thickness
        let w = window ?? make()
        window = w
        if shown != group {
            shown = group
            sky.colors = groupSky(group).map { $0.cgColor }      // fades from the old colour by itself
        }
        let frame = NSRect(x: screen.frame.minX, y: screen.frame.maxY - height, width: screen.frame.width, height: height)
        if w.frame != frame { w.setFrame(frame, display: true) }
        self.fullScreen = fullScreen
        arrange()
        if monitor == nil {
            monitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in self?.pointerMoved() }
        }
    }

    private var fullScreen = false
    private var menusInUse = false
    private var monitor: Any?

    /// In full screen macOS covers the strip in black at the menu bar's own level, so the ribbon goes in
    /// front of it. The menus appear there too when you point at the top, and then it steps back.
    private func arrange() {
        guard let w = window else { return }
        let inFront = fullScreen && !menusInUse
        let level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue - (inFront ? 0 : 1))
        if w.level != level { w.level = level }
        if inFront || !w.isVisible { w.orderFrontRegardless() }
    }

    private func pointerMoved() {
        guard fullScreen, let w = window, w.isVisible else { return }
        let y = NSEvent.mouseLocation.y
        if !menusInUse, y >= w.frame.maxY - 6 {
            menusInUse = true
            arrange()
            waitForMenus()
        }
    }

    /// Comes back once the pointer has left the top and no menu is open.
    private func waitForMenus() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self = self, let w = self.window else { return }
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
            let menuOpen = list.contains { ($0[kCGWindowLayer as String] as? NSNumber)?.intValue == Int(CGWindowLevelForKey(.popUpMenuWindow)) }
            if menuOpen || NSEvent.mouseLocation.y > w.frame.minY - 12 { self.waitForMenus(); return }
            self.menusInUse = false
            self.arrange()
        }
    }

    private func make() -> NSWindow {
        let w = RibbonWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.hasShadow = false
        w.ignoresMouseEvents = true
        w.isExcludedFromWindowsMenu = true
        w.animationBehavior = .none
        w.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue - 1)   // the menus stay on top
        sky.startPoint = CGPoint(x: 0, y: 0.5)
        sky.endPoint = CGPoint(x: 1, y: 0.5)
        let back = NSView()
        back.layer = sky
        back.wantsLayer = true
        let clouds = CloudStrip(look: .white, height: 44, cloud: 95, speed: 7, seed: 5)
        clouds.alphaValue = 0.32         // menu text must stay readable
        clouds.autoresizingMask = [.width, .height]
        back.addSubview(clouds)
        w.contentView = back
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        return w
    }
}
