import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI
import os

// MARK: - Reading desktops (private macOS functions; Apple has no public ones)

enum SpaceReader {
    private typealias ConnectionFn = @convention(c) () -> Int32
    private typealias CopyFn = @convention(c) (Int32) -> Unmanaged<CFArray>?

    private static func symbol(_ names: [String]) -> UnsafeMutableRawPointer? {
        guard let lib = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) else { return nil }
        for name in names {
            if let found = dlsym(lib, name) { return found }
        }
        return nil
    }
    private static let connection: ConnectionFn? =
        symbol(["SLSMainConnectionID", "CGSMainConnectionID"]).map { unsafeBitCast($0, to: ConnectionFn.self) }
    private static let copySpaces: CopyFn? =
        symbol(["SLSCopyManagedDisplaySpaces", "CGSCopyManagedDisplaySpaces"]).map { unsafeBitCast($0, to: CopyFn.self) }

    private typealias WindowSpacesFn = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private static let windowSpaces: WindowSpacesFn? =
        symbol(["SLSCopySpacesForWindows", "CGSCopySpacesForWindows"]).map { unsafeBitCast($0, to: WindowSpacesFn.self) }

    struct WindowInfo { let id: UInt32; let pid: pid_t; let space: UInt64; let area: Double }

    /// Ordinary app windows and the desktop each is on. Reads no window titles or contents.
    static func windows(onScreen: Bool = false) -> [WindowInfo] {
        guard let connection = connection, let windowSpaces = windowSpaces,
              let list = CGWindowListCopyWindowInfo([onScreen ? .optionOnScreenOnly : .optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        var result: [WindowInfo] = []
        for w in list {
            guard (w[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  ((w[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1) > 0,
                  let number = w[kCGWindowNumber as String] as? NSNumber,
                  let pid = (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  let bounds = w[kCGWindowBounds as String] as? [String: Any],
                  ((bounds["Width"] as? NSNumber)?.doubleValue ?? 0) > 120,
                  ((bounds["Height"] as? NSNumber)?.doubleValue ?? 0) > 120,
                  let ids = windowSpaces(connection(), 7, [number] as CFArray)?.takeRetainedValue() as? [NSNumber],
                  ids.count == 1 else { continue }
            result.append(WindowInfo(id: number.uint32Value, pid: pid, space: ids[0].uint64Value,
                                     area: ((bounds["Width"] as? NSNumber)?.doubleValue ?? 0) * ((bounds["Height"] as? NSNumber)?.doubleValue ?? 0)))
        }
        return result
    }

    static func spaces(ofWindow id: UInt32) -> [UInt64] {
        guard let connection = connection, let windowSpaces = windowSpaces,
              let ids = windowSpaces(connection(), 7, [NSNumber(value: id)] as CFArray)?.takeRetainedValue() as? [NSNumber] else { return [] }
        return ids.map { $0.uint64Value }
    }

    private typealias SerialFn = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> Int32
    private typealias FrontFn = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UInt32, UInt32) -> Int32
    private static let serialNumber: SerialFn? =
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), "GetProcessForPID").map { unsafeBitCast($0, to: SerialFn.self) }
    private static let setFront: FrontFn? =
        symbol(["_SLPSSetFrontProcessWithOptions", "SLPSSetFrontProcessWithOptions"]).map { unsafeBitCast($0, to: FrontFn.self) }

    /// Focuses one exact window. macOS then shows the desktop it is on.
    static func focus(window: UInt32, pid: pid_t) -> Bool {
        guard let serialNumber = serialNumber, let setFront = setFront else { return false }
        var psn = ProcessSerialNumber()
        guard serialNumber(pid, &psn) == 0 else { return false }
        return setFront(&psn, window, 0x200) == 0
    }

    private typealias AssignFn = @convention(c) (Int32, pid_t, UInt64) -> Int32
    private static let assignProcess: AssignFn? =
        symbol(["SLSProcessAssignToSpace"]).map { unsafeBitCast($0, to: AssignFn.self) }

    /// Puts every window of one running app on a desktop. Space 0 ends the assignment and
    /// leaves the windows where they are, so new ones open normally again.
    static func assign(_ pid: pid_t, to space: UInt64) -> Bool {
        guard let connection = connection, let assignProcess = assignProcess else { return false }
        return assignProcess(connection(), pid, space) == 0
    }

    private typealias DragFn = @convention(c) (Int32, UInt32) -> Void
    private static let dragMessage: DragFn? =
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CoreDockSendDragWindowMessage").map { unsafeBitCast($0, to: DragFn.self) }

    /// Makes the Dock hold one window, as if you held its title bar, so it comes along when the
    /// desktop switches. Always followed by `letGo`: while the Dock holds a window, swipes don't work.
    static func hold(_ window: UInt32) -> Bool {
        guard let dragMessage = dragMessage else { return false }
        dragMessage(2, 0)
        dragMessage(1, window)
        return true
    }
    static func letGo(_ window: UInt32 = 0) { dragMessage?(2, window) }

    private typealias WindowIDFn = @convention(c) (AXUIElement, UnsafeMutablePointer<UInt32>) -> Int32
    private static let windowID: WindowIDFn? =
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow").map { unsafeBitCast($0, to: WindowIDFn.self) }

    /// Window titles of one app, through Accessibility. macOS mostly lists only the desktop showing now.
    static func titles(of pid: pid_t) -> [UInt32: String] {
        guard let windowID = windowID else { return [:] }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.3)       // don't wait for an app that hangs
        var list: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &list) == .success,
              let windows = list as? [AXUIElement] else { return [:] }
        var result: [UInt32: String] = [:]
        for w in windows {
            var id: UInt32 = 0
            var title: CFTypeRef?
            guard windowID(w, &id) == 0, AXUIElementCopyAttributeValue(w, kAXTitleAttribute as CFString, &title) == .success,
                  let text = title as? String, !text.isEmpty else { continue }
            result[id] = text
        }
        return result
    }

    private typealias MoveFn = @convention(c) (Int32, CFArray, UInt64) -> Void
    private typealias CompatFn = @convention(c) (Int32, UInt64, Int32) -> Int32
    private typealias WorkspaceFn = @convention(c) (Int32, UnsafeMutablePointer<UInt32>, Int32, Int32) -> Int32
    private static let moveWindows: MoveFn? =
        symbol(["SLSMoveWindowsToManagedSpace", "CGSMoveWindowsToManagedSpace"]).map { unsafeBitCast($0, to: MoveFn.self) }
    private static let setCompatID: CompatFn? =
        symbol(["SLSSpaceSetCompatID"]).map { unsafeBitCast($0, to: CompatFn.self) }
    private static let setWorkspace: WorkspaceFn? =
        symbol(["SLSSetWindowListWorkspace"]).map { unsafeBitCast($0, to: WorkspaceFn.self) }

    /// Asks macOS to move windows. It can ignore this without an error, so check afterwards.
    static func move(_ ids: [UInt32], to space: UInt64, secondWay: Bool) {
        guard let connection = connection, !ids.isEmpty else { return }
        if secondWay {
            // Tags the desktop with a temporary number, then sends the windows to that number.
            guard let setCompatID = setCompatID, let setWorkspace = setWorkspace else { return }
            var list = ids
            let tag: Int32 = 0x44475250
            _ = setCompatID(connection(), space, tag)
            _ = setWorkspace(connection(), &list, Int32(list.count), tag)
            _ = setCompatID(connection(), space, 0)
        } else {
            moveWindows?(connection(), ids.map { NSNumber(value: $0) } as CFArray, space)
        }
    }

    private typealias ReorderFn = @convention(c) (Int32, UInt64, CFString, UInt32) -> Int32
    private static let reorderSpace: ReorderFn? =
        symbol(["SLSMoveManagedSpaceToDisplayIndex"]).map { unsafeBitCast($0, to: ReorderFn.self) }

    /// Puts a desktop at a place in the main display's row. Instant, and nothing moves on screen.
    static func reorder(_ space: UInt64, to index: Int) -> Bool {
        guard let connection = connection, let reorderSpace = reorderSpace, let display = mainDisplay()?["Display Identifier"] as? String else { return false }
        return reorderSpace(connection(), space, display as CFString, UInt32(index)) == 0
    }

    private static func spaceID(_ d: [String: Any]) -> UInt64? {
        ((d["id64"] ?? d["ManagedSpaceID"]) as? NSNumber)?.uint64Value
    }

    private static func mainDisplay() -> [String: Any]? {
        guard let connection = connection, let copySpaces = copySpaces,
              let displays = copySpaces(connection())?.takeRetainedValue() as? [[String: Any]] else { return nil }
        var mainID = "Main"
        if let uuid = CGDisplayCreateUUIDFromDisplayID(CGMainDisplayID())?.takeRetainedValue() {
            mainID = CFUUIDCreateString(nil, uuid) as String
        }
        return displays.first { ($0["Display Identifier"] as? String) == mainID } ?? displays.first
    }

    /// Desktops of the main display, left to right, and the one showing now.
    static func read() -> (spaces: [Space], current: UInt64)? {
        guard let display = mainDisplay(),
              let list = display["Spaces"] as? [[String: Any]],
              let now = display["Current Space"] as? [String: Any],
              let current = spaceID(now) else { return nil }
        let spaces: [Space] = list.compactMap { d in
            guard let id = spaceID(d) else { return nil }
            return Space(id: id, isDesktop: ((d["type"] as? NSNumber)?.intValue ?? 0) == 0,
                         key: (d["uuid"] as? String) ?? String(id))
        }
        return spaces.isEmpty ? nil : (spaces, current)
    }
}

// MARK: - Pressing macOS's own shortcuts. From macOS 27.3 this needs a very broad permission,
// so it is only used when macOS already allows it.

enum KeyPress {
    static func send(_ key: CGKeyCode, _ flags: CGEventFlags) {
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
    }

    static func step(right: Bool) {
        send(CGKeyCode(right ? kVK_RightArrow : kVK_LeftArrow), [.maskControl, .maskSecondaryFn, .maskNumericPad])
    }

    /// Uses "Switch to Desktop N" if you turned it on in System Settings.
    static func jump(toDesktop n: Int) -> Bool {
        guard let all = UserDefaults(suiteName: "com.apple.symbolichotkeys")?.dictionary(forKey: "AppleSymbolicHotKeys"),
              let entry = all[String(117 + n)] as? [String: Any],
              (entry["enabled"] as? NSNumber)?.boolValue == true,
              let value = entry["value"] as? [String: Any],
              let p = value["parameters"] as? [NSNumber], p.count >= 3 else { return false }
        send(CGKeyCode(p[1].uint16Value), CGEventFlags(rawValue: p[2].uint64Value))
        return true
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    private let store = UserDefaults.standard
    private let ownID = Bundle.main.bundleIdentifier ?? "local.deskgroups"
    private var statusItem: NSStatusItem!
    private let board = Board()
    private var window: NSWindow?
    private var overlay: MissionControlOverlay?
    private let ribbon = GroupRibbon()
    private var hotKeys: [EventHotKeyRef?] = []
    private var beacon: NSWindow?
    private var bestWay: [Bool: Way] = [:]       // what worked last, for desktops and full-screen apps
    private var keepFocusHere = false
    private var moving = false                   // moving an app right now
    private var placing: [UInt32: UInt64] = [:]  // windows on their way, and the desktop they go to
    private var arranging = false                // reordering desktops ourselves; groups stay as they are
    private var held: UInt32?                    // the window the Dock is carrying for us
    private var arrival: (job: Int, done: (Bool) -> Void)?
    private var titles: [UInt32: String] = [:]   // window titles seen so far; kept in memory only
    private var readingTitles = false

    private var groups: [Group] = []
    private var guarded: Set<String> = []
    private var homes: [String: Int] = [:]       // which group each desktop belongs to
    private var order: [String] = []             // the row as last seen
    private var oldStarts: [Int]?                // groups saved by versions before 3.0
    private var locked = true
    private var returns: [TimeInterval] = []
    private var lastSpace: [Int: UInt64] = [:]   // last place used in each group
    private var shownSpace: UInt64?
    private var previousSpace: UInt64?           // where "go back" returns to
    private var activation: Activation?
    private var lastReturn: TimeInterval = 0
    private var lastSwipe: TimeInterval = -99    // when you last swiped between desktops
    private var swipeTap: CFMachPort?
    private var navigation = 0                   // a new move cancels the old one
    private var navigating = false
    private var events: [String] = []
    /// Read with: log show --last 5m --predicate 'subsystem == "local.deskgroups"'
    private let systemLog = Logger(subsystem: "local.deskgroups", category: "activity")

    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// Only one DeskGroups runs on this Mac. The one just opened replaces any other.
    func applicationWillFinishLaunching(_ notification: Notification) {
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: ownID)
            .filter { $0.processIdentifier != getpid() }
        guard !others.isEmpty else { return }
        others.forEach { _ = $0.terminate() }
        let limit = Date().addingTimeInterval(2)
        while others.contains(where: { !$0.isTerminated }) && Date() < limit {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        for other in others where !other.isTerminated { _ = other.forceTerminate() }
        log("replaced \(others.count) older copy")
    }

    /// For example "Version 1.6 (7), built 30 Dec at 10:25".
    static var versionText: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        var text = "Version \(version) (\(build))"
        if let path = Bundle.main.executablePath,
           let date = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date {
            let f = DateFormatter()
            f.dateFormat = "d MMM 'at' HH:mm"
            text += ", built " + f.string(from: date)
        }
        return text
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        load()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(spaceChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        center.addObserver(self, selector: #selector(appActivated(_:)), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        registerHotKeys()
        SpaceReader.letGo()      // in case an earlier copy was stopped in the middle of a move

        log("grouping rules: \(runSelfTests() ? "all tests passed" : "A TEST FAILED")")
        log("started, may press keys: \(CGPreflightPostEventAccess()), accessibility: \(AXIsProcessTrusted())")
        shownSpace = layout()?.currentID
        refresh()

        board.app = self
        overlay = MissionControlOverlay(layout: { [weak self] in self?.layout() },
                                        dropped: { [weak self] in self?.dropped($0, on: $1, from: $2) }, log: { [weak self] in self?.log($0) })
        buildMainMenu()
        // Stay quiet when macOS opened us at login.
        let event = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = event?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
        if !atLogin { showWindow() }
        if !store.bool(forKey: "welcomed") { showWelcome() }
        readTitles()
        watchSwipes()
        walk()
    }

    func applicationWillTerminate(_ notification: Notification) { letGo() }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return false
    }

    // MARK: Window

    /// The main window lives on one desktop, like any other app's.
    private static let staysPut: NSWindow.CollectionBehavior = [.managed, .fullScreenNone]

    @objc private func showWindow() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 700),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = "DeskGroups"
            w.titlebarAppearsTransparent = true   // the sky runs up behind it
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: BoardView(board: board))
            w.collectionBehavior = Self.staysPut
            w.delegate = self
            w.center()
            window = w
        }
        NSApp.setActivationPolicy(.regular)
        if let l = layout(), let here = l.currentIndex, !l.spaces[here].isDesktop, let w = window,
           let target = desktop(near: here, in: l) {
            // Full-screen apps can't share their space, so it opens on an ordinary desktop of the same group.
            w.collectionBehavior = Self.staysPut
            w.orderFrontRegardless()
            SpaceReader.move([UInt32(w.windowNumber)], to: target, secondWay: false)
            log("window opened on another desktop: \(SpaceReader.spaces(ofWindow: UInt32(w.windowNumber)) == [target])")
            go(to: target, focusWindow: true)
            updateBoard()
            keepBoardFresh()
            return
        }
        // Opening it brings it to the desktop you are on. After that it stays there.
        window?.collectionBehavior = [.moveToActiveSpace, .fullScreenNone]
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.window?.collectionBehavior = Self.staysPut
        }
        updateBoard()
        keepBoardFresh()
    }

    /// The closest ordinary desktop, in the same group if it has one.
    private func desktop(near here: Int, in l: Layout) -> UInt64? {
        let desktops = l.spaces.indices.filter { l.spaces[$0].isDesktop }
        let mine = desktops.filter { l.groupIndex(at: $0) == l.groupIndex(at: here) }
        return (mine.isEmpty ? desktops : mine).min { abs($0 - here) < abs($1 - here) }.map { l.spaces[$0].id }
    }

    @objc func showWelcome() {
        showWindow()
        board.showWelcome = true
    }

    func finishWelcome() {
        store.set(true, forKey: "welcomed")
        board.showWelcome = false
    }

    func windowWillClose(_ notification: Notification) { NSApp.setActivationPolicy(.accessory) }

    private var refreshing = false
    private func keepBoardFresh() {
        guard !refreshing else { return }
        refreshing = true
        tick()
    }

    private func tick() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self = self else { return }
            guard self.window?.isVisible == true else { self.refreshing = false; return }
            self.updateBoard()
            self.readTitles()
            self.tick()
        }
    }

    private func info(_ app: NSRunningApplication) -> AppInfo? {
        guard let id = app.bundleIdentifier, app.activationPolicy == .regular, id != ownID else { return nil }
        return AppInfo(id: id, name: app.localizedName ?? appName(id), icon: app.icon ?? NSImage())
    }

    private func updateBoard() {
        guard window?.isVisible == true else { return }
        let row = layout()
        withAnimation(.spring(duration: 0.35)) { board.layout = row }
        board.openAtLogin = SMAppService.mainApp.status == .enabled
        board.macOSReorders = macOSReorders
        board.locked = locked
        board.log = events.suffix(30).joined(separator: "\n")
        board.canSeeMissionControl = AXIsProcessTrusted()

        var running: [String: AppInfo] = [:]
        var byPid: [pid_t: AppInfo] = [:]
        for app in NSWorkspace.shared.runningApplications {
            if let item = info(app) { running[item.id] = item; byPid[app.processIdentifier] = item }
        }
        board.running = running.values.sorted { $0.name.lowercased() < $1.name.lowercased() }
        let everything = SpaceReader.windows().filter { byPid[$0.pid] != nil }
        let count = Dictionary(grouping: everything, by: { $0.pid }).mapValues { $0.count }
        // A window you just dropped shows in its new place at once, while macOS is still moving it.
        let shown = Dictionary(grouping: everything, by: { placing[$0.id] ?? $0.space }).mapValues { list in
            let here = Dictionary(grouping: list, by: { $0.pid }).mapValues { $0.map { $0.id }.sorted() }
            return list.compactMap { w -> WindowItem? in
                guard let app = byPid[w.pid], let mine = here[w.pid] else { return nil }
                return WindowItem(id: w.id, app: app, title: titles[w.id], number: mine.count > 1 ? (mine.firstIndex(of: w.id) ?? 0) + 1 : nil,
                                  allHere: mine.count > 1 && mine.count == count[w.pid])
            }.sorted { ($0.app.name.lowercased(), $0.id) < ($1.app.name.lowercased(), $1.id) }
        }
        withAnimation(.spring(duration: 0.35)) { board.windows = shown }
        board.guarded = guarded.sorted().map { id in
            if let item = running[id] { return item }
            let path = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?.path
            let icon = path.map { NSWorkspace.shared.icon(forFile: $0) }
                ?? NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage()
            return AppInfo(id: id, name: appName(id), icon: icon)
        }
    }

    /// Asks the open apps for their window titles, off the main thread. Titles stay on this Mac and out of the log.
    private func readTitles() {
        guard AXIsProcessTrusted(), !readingTitles else { return }
        readingTitles = true
        let pids = Set(SpaceReader.windows().map { $0.pid }).subtracting([getpid()])
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var found: [UInt32: String] = [:]
            for pid in pids { found.merge(SpaceReader.titles(of: pid)) { $1 } }
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.readingTitles = false
                let all = self.titles.merging(found) { $1 }
                if all != self.titles { self.titles = all; self.updateBoard() }
            }
        }
    }

    private func buildMainMenu() {
        let main = NSMenu()
        func submenu(_ title: String, _ items: [(String, Selector, String)]) {
            let holder = NSMenuItem()
            let menu = NSMenu(title: title)
            for (name, action, key) in items { menu.addItem(withTitle: name, action: action, keyEquivalent: key) }
            holder.submenu = menu
            main.addItem(holder)
        }
        submenu("DeskGroups", [("Quit DeskGroups", #selector(NSApplication.terminate(_:)), "q")])
        submenu("Edit", [("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
                         ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")])
        submenu("Window", [("Close", #selector(NSWindow.performClose(_:)), "w"), ("Minimise", #selector(NSWindow.performMiniaturize(_:)), "m")])
        NSApp.mainMenu = main
    }

    // MARK: macOS settings

    private let dock = "com.apple.dock" as CFString

    /// "Automatically rearrange Spaces based on most recent use". On unless turned off.
    private var macOSReorders: Bool {
        CFPreferencesAppSynchronize(dock)
        return (CFPreferencesCopyAppValue("mru-spaces" as CFString, dock) as? NSNumber)?.boolValue ?? true
    }

    /// Turns that setting off. The Dock has to restart to notice; macOS reopens it at once.
    func stopReordering() {
        CFPreferencesSetAppValue("mru-spaces" as CFString, kCFBooleanFalse, dock)
        CFPreferencesAppSynchronize(dock)
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").forEach { _ = $0.forceTerminate() }
        log("asked macOS to keep the desktop order")
        updateBoard()
    }

    func askForAccess() {
        let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(prompt)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Changes made in the window

    func rename(group: Int, to name: String) {
        guard groups.indices.contains(group) else { return }
        groups[group].name = name
        save()
    }

    func remove(group: Int) {
        guard groups.count > 1, groups.indices.contains(group) else { return }
        let heir = groups[group > 0 ? group - 1 : 1].id
        let gone = groups[group].id
        homes = homes.mapValues { $0 == gone ? heir : $0 }
        groups.remove(at: group)
        save()
        gather()
    }

    @discardableResult
    func addGroup() -> Int {
        let id = (groups.map { $0.id }.max() ?? 0) + 1
        groups.append(Group(id: id, name: freeName()))
        save()
        return id
    }

    /// A new group that takes this desktop and the ones after it in the same group.
    func splitGroup(at space: UInt64, name: String = "New group") {
        guard let l = layout(), let i = l.index(of: space) else { return }
        let taken = l.members(of: l.groupIndex(at: i)).filter { $0 >= i }.map { l.spaces[$0].key }
        let id = (groups.map { $0.id }.max() ?? 0) + 1
        groups.insert(Group(id: id, name: name), at: l.groupIndex(at: i) + 1)
        for key in taken { homes[key] = id }
        save()
    }

    func newGroup(with space: UInt64) {
        let id = addGroup()
        if let i = groups.firstIndex(where: { $0.id == id }) { _ = moveDesktop(space, toGroup: i) }
    }

    /// Moves a whole group past its neighbour in the row of desktops. The shortcut numbers follow, so
    /// the leftmost of the two keeps the lower number.
    func shift(group: Int, by step: Int) {
        guard let l = layout(), groups.indices.contains(group) else { return }
        let row = l.spaces.map { $0.key }, id = groups[group].id
        guard let wanted = Arrange.moved(id, by: step, row, homes) else { NSSound.beep(); return }
        let sequence = Arrange.sequence(row, homes)
        let other = sequence.firstIndex(of: id).flatMap { at in groups.firstIndex { $0.id == sequence[at + step] } }
        log("moving group \(group + 1) \(step < 0 ? "left" : "right")")
        arrange(wanted) { [weak self] done in
            guard let self = self else { return }
            if done, let other = other, (group < other) == (step > 0), self.groups.indices.contains(max(group, other)) { self.groups.swapAt(group, other) }
            self.save()
            if !done { self.board.message = "macOS didn't let DeskGroups move that group." ; NSSound.beep() }
        }
    }

    func canShift(group: Int, by step: Int) -> Bool {
        guard groups.indices.contains(group) else { return false }
        return Arrange.moved(groups[group].id, by: step, order, homes) != nil
    }

    /// Brings desktops that are away from their group next to it.
    func gather() {
        guard let l = layout() else { return }
        let row = l.spaces.map { $0.key }
        let wanted = Arrange.gathered(row, homes)
        if wanted != row { arrange(wanted) { [weak self] _ in self?.updateBoard() } }
    }

    /// Reorders the row, one desktop at a time, checking each step.
    private func arrange(_ wanted: [String], steps: Int = 0, done: @escaping (Bool) -> Void) {
        arranging = true
        guard let l = layout() else { arranging = false; done(false); return }
        let row = l.spaces.map { $0.key }
        guard let move = Arrange.nextMove(from: row, to: wanted), steps < 40,
              let space = l.spaces.first(where: { $0.key == move.key }), SpaceReader.reorder(space.id, to: move.index) else {
            arranging = false
            log("reordering desktops: \(row == wanted ? "done" : "stopped") after \(steps) moves")
            done(row == wanted)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in self?.arrange(wanted, steps: steps + 1, done: done) }
    }

    func moveDesktop(_ space: UInt64, toGroup target: Int) -> Bool {
        guard let l = layout(), let i = l.index(of: space), groups.indices.contains(target) else { return false }
        homes[l.spaces[i].key] = groups[target].id
        save()
        gather()
        return true
    }

    /// Moves one window to another desktop. If it is its app's only window, macOS can do that at once.
    /// Otherwise the Dock carries it there, which shows the other desktop for a moment, and you come back.
    func moveWindow(_ id: UInt32, to target: UInt64) {
        guard !moving else { NSSound.beep(); return }
        let all = SpaceReader.windows()
        guard let w = all.first(where: { $0.id == id }), let l = layout(), let from = l.index(of: w.space), let to = l.index(of: target) else {
            log("move window: it is no longer there")
            board.message = "That window is no longer there."
            NSSound.beep()
            updateBoard()
            return
        }
        guard w.space != target else { return }
        guard l.spaces[from].isDesktop, l.spaces[to].isDesktop || Prefs.allowsFullScreen else {
            NSSound.beep()
            board.message = l.spaces[from].isDesktop ? "Apps can't be dropped on a full-screen app. You can allow it in the settings below."
                                                     : "Full-screen apps can't be moved. Leave full screen first."
            return
        }
        guard l.spaces[to].isDesktop else { openUp(target, for: id); return }
        placing = [id: target]
        defer { updateBoard() }
        let name = NSRunningApplication(processIdentifier: w.pid)?.localizedName ?? "window"
        let number = l.desktopNumber(at: to)
        if all.filter({ $0.pid == w.pid }).count == 1 {
            moving = true
            board.message = "Moving \(name) to desktop \(number)…"
            log("move \(name) to desktop \(number): its only window, accepted: \(SpaceReader.assign(w.pid, to: target))")
            waitForMove([id], pids: [w.pid], name: name, to: target, number: number, checks: 0)
            return
        }
        let origin = l.currentID
        let wasInFront = NSApp.isActive && window?.isKeyWindow == true
        moving = true
        log("move one \(name) window to desktop \(number): carrying it")

        func finished(_ carried: Bool) {
            moving = false
            placing = [:]
            let arrived = carried && SpaceReader.spaces(ofWindow: id) == [target]
            log("move one \(name) window: \(arrived ? "arrived" : "did not move")")
            board.message = arrived ? "Moved the \(name) window to desktop \(number)." : "macOS didn't move that \(name) window."
            if !arrived { NSSound.beep() }
            updateBoard()
        }
        func carry() {
            guard SpaceReader.hold(id) else { finished(false); return }
            held = id
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                guard let self = self, self.held == id else { finished(false); return }
                self.go(to: target, carrying: id) { arrived in
                    guard self.layout()?.currentID != origin else { finished(arrived); return }
                    let text = self.board.message
                    self.go(to: origin, focusWindow: wasInFront) { _ in finished(arrived) }
                    self.board.message = text
                }
            }
            // Whatever happens, never leave the Dock holding a window.
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
                if self?.held == id { self?.letGo() }
            }
        }
        if origin == w.space { carry() } else { go(to: w.space) { $0 ? carry() : finished(false) } }
    }

    /// macOS never lets a window into a full-screen app's space. So that app leaves full screen first,
    /// and the window then joins it on the desktop where it lands. Only when the setting allows it.
    private func openUp(_ space: UInt64, for id: UInt32) {
        func full(_ pid: pid_t) -> AXUIElement? {
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 1)
            func value(_ of: AXUIElement, _ name: String) -> CFTypeRef? {
                var v: CFTypeRef?
                return AXUIElementCopyAttributeValue(of, name as CFString, &v) == .success ? v : nil
            }
            let main = [kAXMainWindowAttribute, kAXFocusedWindowAttribute].compactMap { value(app, $0) }
                .filter { CFGetTypeID($0) == AXUIElementGetTypeID() }.map { $0 as! AXUIElement }
            let found = (value(app, kAXWindowsAttribute) as? [AXUIElement] ?? []) + main
            let open = found.filter { value($0, "AXFullScreen") as? Bool == true }
            // With two full-screen windows there is no telling which one this space holds.
            return open.first.flatMap { one in open.allSatisfy { CFEqual($0, one) } ? one : nil }
        }
        let hosts = SpaceReader.windows().filter { $0.space == space }
        guard let host = hosts.first(where: { full($0.pid) != nil }), let element = full(host.pid),
              AXUIElementSetAttributeValue(element, "AXFullScreen" as CFString, kCFBooleanFalse) == .success else {
            log("drop on full screen: that app can't be taken out of full screen")
            board.message = "That app couldn't be taken out of full screen."
            NSSound.beep()
            return
        }
        let mine = Set(hosts.filter { $0.pid == host.pid }.map { $0.id })
        moving = true
        board.message = "Leaving full screen…"
        log("drop on full screen: taking the app out of full screen")
        func wait(_ checks: Int) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                guard let self = self else { return }
                let desktops = Set(self.layout()?.spaces.filter { $0.isDesktop }.map { $0.id } ?? [])
                let landed = SpaceReader.windows().first { mine.contains($0.id) && desktops.contains($0.space) }?.space
                if landed == nil, checks < 16 { wait(checks + 1); return }
                self.moving = false
                self.log("drop on full screen: \(landed == nil ? "it stayed full screen" : "it left full screen")")
                if let landed = landed { self.board.message = "Both apps are on the same desktop now."; self.moveWindow(id, to: landed) }
                else { self.board.message = "That app stayed in full screen."; NSSound.beep() }
                self.updateBoard()
            }
        }
        wait(0)
    }

    private func letGo() {
        guard let id = held else { return }
        SpaceReader.letGo(id)
        held = nil
    }

    /// Moves all of an app's windows at once. Only offered when they are all on one desktop.
    func moveApp(_ bundleID: String, from source: UInt64, to target: UInt64) {
        let name = appName(bundleID)
        guard !moving else {
            log("move \(name): another move is still running")
            NSSound.beep()
            return
        }
        guard source != target, let l = layout(), let from = l.index(of: source), let to = l.index(of: target) else {
            log("move \(name): that desktop is no longer there")
            updateBoard()
            return
        }
        guard l.spaces[from].isDesktop, l.spaces[to].isDesktop else {
            NSSound.beep()
            board.message = "Full-screen apps can't be moved. Leave full screen first."
            return
        }
        // Only the copies with a window on that desktop, so your separate Claudes stay separate.
        let running = Set(NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier == bundleID }.map { $0.processIdentifier })
        let here = SpaceReader.windows().filter { $0.space == source && running.contains($0.pid) }
        guard !here.isEmpty else {
            log("move \(name): no windows found on that desktop")
            board.message = "\(name) has no window on that desktop any more."
            NSSound.beep()
            updateBoard()
            return
        }
        let pids = Set(here.map { $0.pid })
        let ids = Set(here.map { $0.id })
        let number = l.desktopNumber(at: to)
        moving = true
        board.message = "Moving \(name) to desktop \(number)…"
        let accepted = pids.filter { SpaceReader.assign($0, to: target) }.count
        log("move \(name) to desktop \(number): \(ids.count) windows, \(accepted) of \(pids.count) copies accepted")
        waitForMove(ids, pids: pids, name: name, to: target, number: number, checks: 0)
    }

    private func waitForMove(_ ids: Set<UInt32>, pids: Set<pid_t>, name: String, to target: UInt64, number: Int, checks: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self = self else { return }
            let arrived = SpaceReader.windows().filter { $0.space == target && ids.contains($0.id) }.count
            if arrived < ids.count && checks < 15 {
                self.waitForMove(ids, pids: pids, name: name, to: target, number: number, checks: checks + 1)
                return
            }
            for pid in pids { _ = SpaceReader.assign(pid, to: 0) }
            self.moving = false
            self.placing = [:]
            self.log("move \(name): \(arrived) of \(ids.count) windows arrived")
            if arrived == ids.count {
                self.board.message = "Moved \(name) to desktop \(number)."
            } else {
                NSSound.beep()
                self.board.message = "Only \(arrived) of \(ids.count) \(name) windows reached desktop \(number)."
            }
            self.updateBoard()
        }
    }

    func setGuard(_ id: String, on: Bool) {
        if on { guarded.insert(id) } else { guarded.remove(id) }
        save()
    }

    // MARK: Settings

    private func load() {
        struct Saved: Codable { var groups: [Group]; var homes: [String: Int]; var order: [String] }
        struct Old: Codable { var name: String; var start: Int }
        if let data = store.data(forKey: "membership"), let saved = try? JSONDecoder().decode(Saved.self, from: data), !saved.groups.isEmpty {
            (groups, homes, order) = (saved.groups, saved.homes, saved.order)
        } else {
            let old = store.data(forKey: "groups").flatMap { try? JSONDecoder().decode([Old].self, from: $0) }
                ?? [Old(name: "Group A", start: 1), Old(name: "Group B", start: 3)]
            groups = old.enumerated().map { Group(id: $0.offset + 1, name: $0.element.name) }
            oldStarts = old.map { $0.start }
        }
        locked = store.object(forKey: "locked") as? Bool ?? true
        guarded = Set(store.stringArray(forKey: "guarded") ?? ["com.apple.dt.Xcode", "com.apple.iphonesimulator"])
    }

    private func save() {
        remember()
        store.set(Array(guarded), forKey: "guarded")
        store.set(locked, forKey: "locked")
        lastSpace = [:]
        board.message = ""
        refresh()
    }

    private func remember() {
        struct Saved: Codable { var groups: [Group]; var homes: [String: Int]; var order: [String] }
        store.set(try? JSONEncoder().encode(Saved(groups: groups, homes: homes, order: order)), forKey: "membership")
    }

    private func layout() -> Layout? {
        guard let now = SpaceReader.read() else { return nil }
        let row = now.spaces.map { $0.key }
        if row != order {
            if let starts = oldStarts {
                var number = 0
                for space in now.spaces {
                    if space.isDesktop { number += 1 }
                    homes[space.key] = groups[starts.lastIndex { $0 <= max(1, number) } ?? 0].id
                }
                oldStarts = nil
            } else {
                // While you drag, macOS reorders the row live. Groups wait until you let go: see `dropped`.
                let dragging = overlay?.isDragging ?? false
                let inMissionControl = overlay.map { $0.isOpen || self.now - $0.closedAt < 1 } ?? false
                let after = Homes.follow(homes, old: order, new: row, likely: overlay?.nearest(in: row) ?? [],
                                         byHand: !dragging && !arranging && (inMissionControl || !AXIsProcessTrusted()))
                let changed = row.filter { homes[$0] != nil && homes[$0] != after[$0] }.count
                log("row changed: \(order.count) to \(row.count) places, \(changed) moved to another group")
                homes = after
            }
            order = row
            remember()
        }
        return Layout(spaces: now.spaces, currentID: now.current, groups: groups, homes: homes)
    }

    /// You let go of a desktop in Mission Control.
    private func dropped(_ key: String, on target: Drop, from old: [String]) {
        guard let l = layout() else { return }
        let fresh = (groups.map { $0.id }.max() ?? 0) + 1
        let after = Homes.drop(homes, old: old, row: l.spaces.map { $0.key }, key: key, on: target, fresh: fresh)
        let before = homes[key]
        log("dropped desktop on \(target): group \(before ?? 0) to \(after[key] ?? 0), order \(old == l.spaces.map { $0.key } ? "same" : "changed")")
        guard after != homes else { return }
        if after[key] == fresh { groups.append(Group(id: fresh, name: freeName())) }
        homes = after
        save()
    }

    /// "New group", then "New group 2" and so on, so two groups never share a name.
    private func freeName() -> String {
        let taken = Set(groups.map { $0.name })
        return (1...).lazy.map { $0 == 1 ? "New group" : "New group \($0)" }.first { !taken.contains($0) }!
    }

    private func refresh() {
        updateBoard()
        guard let l = layout() else {
            statusItem.button?.title = "Groups ⚠︎"
            ribbon.show(group: nil, fullScreen: false)
            return
        }
        statusItem.button?.title = l.label
        ribbon.show(group: l.currentGroup.map { l.groups[$0].colour }, fullScreen: l.currentIndex.map { !l.spaces[$0].isDesktop } ?? false)
        // Desktops we only pass through on the way don't count as "last used".
        if !navigating, let g = l.currentGroup { lastSpace[g] = l.currentID }
    }

    func log(_ text: String) {
        events.append(String(format: "%.2f  ", now) + text)
        if events.count > 200 { events.removeFirst() }
        systemLog.notice("\(text, privacy: .public)")
        if window?.isVisible == true { board.log = events.suffix(30).joined(separator: "\n") }
    }

    // MARK: Noticing changes

    @objc private func appActivated(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              let id = app.bundleIdentifier, !navigating,
              id != "com.apple.loginwindow" else { return }      // unlocking the Mac pulls nobody
        let click = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown)
        // Cmd+Tab ends with a modifier key coming up.
        let modifier = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .flagsChanged)
        let deliberate = click < 1.0 || modifier < 0.6
        activation = Activation(bundleID: id, time: now, deliberate: deliberate)
        log("app \(id), by you: \(deliberate)")
    }

    @objc private func spaceChanged() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.readTitles() }
        guard let l = layout() else { refresh(); return }
        let from = shownSpace
        guard l.currentID != from else { refresh(); return }
        shownSpace = l.currentID
        let fromGroup = from.flatMap { l.groupIndex(of: $0) }
        log("desktop \(l.label), from group \(fromGroup.map(String.init) ?? "?"), own move: \(navigating)")

        if !navigating, let from = from, pulledAway(from: fromGroup, to: l.currentGroup) {
            lastReturn = now
            returns.append(now)
            log("bringing you back: \(activation?.bundleID ?? "an app") pulled you")
            statusItem.button?.title = "↩︎ " + l.label
            go(to: from)
            return
        }
        if !navigating, fromGroup != l.currentGroup, let from = from { previousSpace = from }
        refresh()
    }

    private func pulledAway(from: Int?, to: Int?) -> Bool {
        // In Mission Control you are arranging desktops yourself.
        if let overlay = overlay, overlay.isOpen || now - overlay.closedAt < 1 { return false }
        guard locked else {
            return Guardian.shouldReturn(from: from, to: to, activation: activation, now: now,
                                         guarded: guarded, lastReturn: lastReturn)
        }
        returns = returns.filter { now - $0 < 10 }
        let click = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown)
        let key = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .flagsChanged)
        let since = activation.map { now - $0.time }
        // You opened that app yourself; a full-screen app can take over a second to slide in after the click.
        if let a = activation, a.deliberate, now - a.time <= 2 { return false }
        if from != to { log(String(format: "lock: app %.2fs, swipe %.1fs, click %.1fs, key %.1fs ago", since ?? -1, now - lastSwipe, click, key)) }
        return Lock.shouldReturn(from: from, to: to, sinceActivation: since, sinceSwipe: now - lastSwipe,
                                 sinceClick: click, sinceKey: key, recentReturns: returns.count)
    }

    /// Notices trackpad swipes between desktops. It only listens, and only when macOS already allows it.
    private func watchSwipes() {
        guard swipeTap == nil, CGPreflightListenEventAccess() else { return }
        let dockControl: UInt64 = 30          // the event macOS sends while you swipe with three or four fingers
        let me = Unmanaged.passUnretained(self).toOpaque()
        swipeTap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                                     eventsOfInterest: CGEventMask(1 << dockControl), callback: { _, type, event, me in
            if let me = me {
                let app = Unmanaged<AppDelegate>.fromOpaque(me).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let tap = app.swipeTap { CGEvent.tapEnable(tap: tap, enable: true) }
                } else { app.lastSwipe = app.now }
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: me)
        if let tap = swipeTap { CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes) }
        log("watching swipes: \(swipeTap != nil)")
    }

    func setLocked(_ on: Bool) {
        locked = on
        save()
    }

    // MARK: Moving

    private enum Way: String { case keys, beacon, beaconFront, window, app }

    /// `then` is told whether it got there, also when another move takes over.
    func go(to target: UInt64, focusWindow: Bool = false, carrying: UInt32? = nil, then: ((Bool) -> Void)? = nil) {
        guard let l = layout(), let there = l.index(of: target), l.currentID != target else { then?(layout()?.currentID == target); return }
        navigation += 1
        if held != carrying { letGo() }
        let replaced = arrival
        arrival = then.map { (navigation, $0) }
        replaced?.done(false)
        navigating = true
        keepFocusHere = focusWindow || (NSApp.isActive && window?.isKeyWindow == true)
        let isDesktop = l.spaces[there].isDesktop
        var ways: [Way] = isDesktop ? [.beacon, .beaconFront, .beacon, .window, .keys] : [.app, .window, .app, .window, .keys]
        if let best = bestWay[isDesktop], ways.first != best { ways.insert(best, at: 0) }
        attempt(target, isDesktop: isDesktop, job: navigation, ways: ways)
    }

    private func attempt(_ target: UInt64, isDesktop: Bool, job: Int, ways: [Way]) {
        guard job == navigation else { return }
        guard let way = ways.first else {
            log("macOS did not switch desktop")
            board.message = "macOS didn't switch desktop. Try again in a moment."
            NSSound.beep()
            clearBeacon()
            letGo()
            finish(job)
            arrived(false, job)
            return
        }
        let rest = Array(ways.dropFirst())
        guard start(way, target) else { attempt(target, isDesktop: isDesktop, job: job, ways: rest); return }
        watch(target, job: job, checks: 0) { [weak self] arrived in
            guard let self = self else { return }
            self.log("way \(way.rawValue): \(arrived ? "arrived" : "no change")")
            if arrived {
                self.bestWay[isDesktop] = way
                self.board.message = ""
                self.settle(target, job: job)
            } else {
                self.attempt(target, isDesktop: isDesktop, job: job, ways: rest)
            }
        }
    }

    private func start(_ way: Way, _ target: UInt64) -> Bool {
        guard let l = layout(), let here = l.currentIndex, let there = l.index(of: target) else { return false }
        switch way {
        case .keys:
            guard CGPreflightPostEventAccess() else { return false }
            if l.spaces[there].isDesktop, KeyPress.jump(toDesktop: l.desktopNumber(at: there)) { return true }
            guard abs(there - here) == 1 else { return false }
            KeyPress.step(right: there > here)
            return true
        case .beacon, .beaconFront:
            clearBeacon()
            let b = makeBeacon()
            beacon = b
            b.orderFrontRegardless()
            let id = UInt32(b.windowNumber)
            SpaceReader.move([id], to: target, secondWay: false)
            if SpaceReader.spaces(ofWindow: id) != [target] { SpaceReader.move([id], to: target, secondWay: true) }
            let placed = SpaceReader.spaces(ofWindow: id) == [target]
            log("beacon placed: \(placed)")
            guard placed else { return false }
            if way == .beacon {
                NSApp.activate(ignoringOtherApps: true)
                b.makeKeyAndOrderFront(nil)
                return true
            }
            return SpaceReader.focus(window: id, pid: getpid())
        case .window:
            guard let w = biggestWindow(on: target) else { return false }
            return SpaceReader.focus(window: w.id, pid: w.pid)
        case .app:
            guard let w = biggestWindow(on: target), let app = NSRunningApplication(processIdentifier: w.pid) else { return false }
            _ = SpaceReader.focus(window: w.id, pid: w.pid)
            return app.activate(options: [.activateAllWindows])
        }
    }

    private func biggestWindow(on space: UInt64) -> SpaceReader.WindowInfo? {
        SpaceReader.windows().filter { $0.space == space && $0.pid != getpid() }.max { $0.area < $1.area }
    }

    private func watch(_ target: UInt64, job: Int, checks: Int, done: @escaping (Bool) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self = self, job == self.navigation else { return }
            if self.layout()?.currentID == target { done(true) }
            else if checks >= 24 { done(false) }
            else { self.watch(target, job: job, checks: checks + 1, done: done) }
        }
    }

    /// Removes the beacon and gives the keyboard to whatever is in front on the new desktop.
    private func settle(_ target: UInt64, job: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self = self, job == self.navigation else { return }
            self.letGo()
            self.clearBeacon()
            // Focusing the main window from another desktop would pull you back to it.
            if self.keepFocusHere, let w = self.window, SpaceReader.spaces(ofWindow: UInt32(w.windowNumber)) == [target] {
                w.makeKeyAndOrderFront(nil)
            } else if let w = SpaceReader.windows(onScreen: true).first(where: { $0.space == target && $0.pid != getpid() }) {
                _ = SpaceReader.focus(window: w.id, pid: w.pid)
            }
            self.finish(job)
            self.arrived(true, job)
        }
    }

    private func arrived(_ ok: Bool, _ job: Int) {
        guard let waiting = arrival, waiting.job == job else { return }
        arrival = nil
        // The window that just got the focus needs a moment, or macOS would switch back to it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { waiting.done(ok) }
    }

    /// A tiny, nearly invisible window. Focusing it on another desktop makes macOS go there.
    private func makeBeacon() -> NSWindow {
        let corner = NSScreen.main?.visibleFrame.origin ?? NSPoint.zero
        let b = NSWindow(contentRect: NSRect(x: corner.x + 4, y: corner.y + 4, width: 40, height: 40),
                         styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        b.titleVisibility = .hidden
        b.titlebarAppearsTransparent = true
        b.isReleasedWhenClosed = false
        b.isOpaque = false
        b.backgroundColor = .clear
        b.alphaValue = 0.02
        b.hasShadow = false
        b.ignoresMouseEvents = true
        b.isExcludedFromWindowsMenu = true
        b.animationBehavior = .none
        b.collectionBehavior = [.managed, .ignoresCycle]
        return b
    }

    private func clearBeacon() {
        beacon?.orderOut(nil)
        beacon = nil
    }

    private func finish(_ job: Int) {
        // Short pause so the last desktop notification still counts as our own move.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self = self, self.navigation == job else { return }
            self.navigating = false
            self.shownSpace = self.layout()?.currentID
            self.refresh()
        }
    }

    func open(group: Int) {
        guard let l = layout(), l.groups.indices.contains(group), l.currentGroup != group else { return }
        let members = l.members(of: group)
        guard let first = members.first else { NSSound.beep(); return }
        var target = l.spaces[first].id
        if let last = lastSpace[group], l.groupIndex(of: last) == group { target = last }
        previousSpace = l.currentID
        go(to: target)
    }

    private func moveInsideGroup(_ delta: Int) {
        guard let l = layout() else { return }
        if let target = l.neighbour(delta) { go(to: target) } else { NSSound.beep() }
    }

    private func goBack() {
        guard let l = layout(), let target = previousSpace, l.index(of: target) != nil else { NSSound.beep(); return }
        previousSpace = l.currentID
        go(to: target)
    }

    // MARK: Shortcuts

    private func registerHotKeys() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let number = Int(id.id)
            DispatchQueue.main.async { (NSApplication.shared.delegate as? AppDelegate)?.hotKey(number) }
            return noErr
        }, 1, &type, nil, nil)

        let digits = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
        var keys: [(Int, Int)] = digits.enumerated().map { ($0.offset + 1, $0.element) }
        keys += [(20, kVK_LeftArrow), (21, kVK_RightArrow), (22, kVK_ANSI_B)]
        for (number, key) in keys {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x44475250), id: UInt32(number))
            let status = RegisterEventHotKey(UInt32(key), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &ref)
            if status != noErr { log("shortcut \(number) is not available") }
            hotKeys.append(ref)
        }
    }

    /// For testing on a real screen, because macOS drops made-up key presses:
    /// `--walk 2,21,1,0` does shortcut 2, next, shortcut 1, then opens the window, 2 seconds apart.
    /// `w123>45` moves window 123 to the desktop with id 45. `g1>-1` moves the second group left.
    private func walk() {
        guard let at = CommandLine.arguments.firstIndex(of: "--walk"), CommandLine.arguments.indices.contains(at + 1) else { return }
        for (i, step) in CommandLine.arguments[at + 1].split(separator: ",").map({ String($0) }).enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3 + Double(i) * 2) { [weak self] in
                guard let self = self else { return }
                self.log("walk: step \(step)")
                if step.hasPrefix("w") {
                    let parts = step.dropFirst().split(separator: ">")
                    if parts.count == 2, let id = UInt32(parts[0]), let space = UInt64(parts[1]) { self.moveWindow(id, to: space) }
                } else if step.hasPrefix("g") {
                    let parts = step.dropFirst().split(separator: ">").compactMap { Int($0) }
                    if parts.count == 2 { self.shift(group: parts[0], by: parts[1]) }
                } else if step == "0" { self.showWindow() } else if let key = Int(step) { self.hotKey(key) }
            }
        }
    }

    func hotKey(_ number: Int) {
        switch number {
        case 1...9: open(group: number - 1)
        case 20: moveInsideGroup(-1)
        case 21: moveInsideGroup(1)
        case 22: goBack()
        default: break
        }
    }

    // MARK: Menu

    private func add(_ menu: NSMenu, _ title: String, _ action: Selector?, on: Bool = false, value: Any? = nil) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = on ? .on : .off
        item.representedObject = value
        menu.addItem(item)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let l = layout() else {
            add(menu, "This macOS version doesn't let DeskGroups read desktops", nil)
            add(menu, "Copy log", #selector(copyLog))
            add(menu, "Quit DeskGroups", #selector(quit))
            return
        }
        add(menu, "Open DeskGroups…", #selector(showWindow))
        menu.addItem(.separator())
        for (i, g) in l.groups.enumerated() {
            let count = l.members(of: i).count
            let range = count == 0 ? "empty" : count == 1 ? "1 desktop" : "\(count) desktops"
            add(menu, "\(g.name)  (\(range))   ⌃⌥\(i + 1)", #selector(menuGroup(_:)), on: i == l.currentGroup, value: i)
        }
        menu.addItem(.separator())
        add(menu, "Previous in group   ⌃⌥←", #selector(menuPrevious))
        add(menu, "Next in group   ⌃⌥→", #selector(menuNext))
        add(menu, "Go back to last group   ⌃⌥B", #selector(menuBack))
        menu.addItem(.separator())
        let mine = l.currentGroup ?? -1
        add(menu, "Move this group left", canShift(group: mine, by: -1) ? #selector(groupLeft) : nil)
        add(menu, "Move this group right", canShift(group: mine, by: 1) ? #selector(groupRight) : nil)
        add(menu, "Rename this group…", #selector(renameGroup))
        add(menu, "Start a new group at this desktop…", #selector(newGroupHere))
        add(menu, "Join this group to the one before it", (l.currentGroup ?? 0) > 0 ? #selector(removeGroup) : nil)
        menu.addItem(.separator())

        let guardMenu = NSMenu()
        for id in guarded.sorted() { add(guardMenu, appName(id), #selector(toggleGuard(_:)), on: true, value: id) }
        if let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier, !guarded.contains(front), front != ownID {
            guardMenu.addItem(.separator())
            add(guardMenu, "Add \(appName(front))", #selector(toggleGuard(_:)), value: front)
        }
        let guardItem = NSMenuItem(title: "Bring me back when pulled away by", action: nil, keyEquivalent: "")
        guardItem.submenu = guardMenu
        menu.addItem(guardItem)

        add(menu, "Open at login", #selector(toggleLogin), on: SMAppService.mainApp.status == .enabled)
        add(menu, "Welcome guide…", #selector(showWelcome))
        add(menu, "Copy log", #selector(copyLog))
        add(menu, "Quit DeskGroups", #selector(quit))
    }

    private func appName(_ id: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else {
            return id == "com.apple.iphonesimulator" ? "Simulator" : id
        }
        return url.deletingPathExtension().lastPathComponent
    }

    private func ask(_ title: String, _ text: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.stringValue = text
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

    @objc private func menuGroup(_ sender: NSMenuItem) {
        if let i = sender.representedObject as? Int { open(group: i) }
    }
    @objc private func groupLeft() { if let g = layout()?.currentGroup { shift(group: g, by: -1) } }
    @objc private func groupRight() { if let g = layout()?.currentGroup { shift(group: g, by: 1) } }
    @objc private func menuPrevious() { moveInsideGroup(-1) }
    @objc private func menuNext() { moveInsideGroup(1) }
    @objc private func menuBack() { goBack() }

    @objc private func renameGroup() {
        guard let g = layout()?.currentGroup, let name = ask("Rename this group", groups[g].name) else { return }
        groups[g].name = name
        save()
    }

    @objc private func newGroupHere() {
        guard let here = layout()?.currentID, let name = ask("New group starting at this desktop", "New group") else { return }
        splitGroup(at: here, name: name)
    }

    @objc private func removeGroup() {
        if let g = layout()?.currentGroup, g > 0 { remove(group: g) }
    }

    @objc private func toggleGuard(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        if guarded.contains(id) { guarded.remove(id) } else { guarded.insert(id) }
        save()
    }

    @objc func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
        } catch { log("open at login: \(error.localizedDescription)"); NSSound.beep() }
        updateBoard()
    }

    @objc func copyLog() {
        let version = ProcessInfo.processInfo.operatingSystemVersionString
        let row = layout().map { l in l.spaces.map { ($0.isDesktop ? "D" : "F") + ($0.id == l.currentID ? "*" : "") }.joined(separator: " ") }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString((["DeskGroups, \(AppDelegate.versionText), macOS \(version)", "at: \(Bundle.main.bundlePath)", "row: \(row ?? "unreadable")"] + events).joined(separator: "\n"), forType: .string)
    }

    @objc private func quit() { NSApp.terminate(nil) }
}

if CommandLine.arguments.contains("--selftest") {
    exit(runSelfTests() ? 0 : 1)
}
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
