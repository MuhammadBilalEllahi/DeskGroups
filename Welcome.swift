import SwiftUI

/// First-run guide. Each step shows live whether it is done, and only one asks for a permission.
struct WelcomeView: View {
    @ObservedObject var board: Board
    @State private var step = 0
    private let last = 4

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 18) {
                switch step {
                case 0: intro
                case 1: order
                case 2: permission
                case 3: lock
                default: finish
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 26)
            .frame(maxWidth: .infinity)
            .cloudCard(radius: 20)
            .padding(.horizontal, 24)
            .padding(.top, 28)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            footer
                .background(Sky.card.opacity(0.94))
        }
        .frame(width: 560, height: 480)
        .background(SkyScene())
    }

    private var footer: some View {
        HStack {
            Button("Back") { step -= 1 }
                .opacity(step > 0 ? 1 : 0)
                .disabled(step == 0)
            Spacer()
            HStack(spacing: 7) {
                ForEach(0...last, id: \.self) { i in
                    Circle().fill(i == step ? Color.accentColor : Color.secondary.opacity(0.3)).frame(width: 7, height: 7)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Step \(step + 1) of \(last + 1)")
            Spacer()
            Button(step == last ? "Start Using DeskGroups" : "Continue") {
                if step == last { board.app?.finishWelcome() } else { step += 1 }
            }
            .keyboardShortcut(.defaultAction)
        }
        .padding(16)
    }

    private func heading(_ title: String, _ text: String) -> some View {
        VStack(spacing: 8) {
            Text(title).font(.title.bold()).multilineTextAlignment(.center)
            Text(text).foregroundColor(Sky.quiet).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Steps

    private var intro: some View {
        Group2 {
            heading("Put your desktops into groups",
                    "Keep work, personal and side projects apart. Each group is a set of desktops you can jump to and stay inside.")
            HStack(spacing: 14) {
                sample("Work", 0, 3)
                sample("Personal", 1, 2)
            }
            .padding(.top, 14)
        }
    }

    private func sample(_ name: String, _ colour: Int, _ count: Int) -> some View {
        VStack(spacing: 8) {
            Text(name).font(.caption.bold()).foregroundColor(.white)
                .padding(.horizontal, 10).padding(.vertical, 3)
                .background(Capsule().fill(groupColor(colour)))
            HStack(spacing: 8) {
                ForEach(0..<count, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.18)).frame(width: 66, height: 44)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(groupColor(colour).opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(groupColor(colour), lineWidth: 1.5))
    }

    private var order: some View {
        Group2 {
            heading("Stop macOS shuffling your desktops",
                    "macOS moves desktops around by recent use, which would mix up your groups. DeskGroups can turn that off. The Dock restarts for a second.")
            StatusRow(done: !board.macOSReorders, doneText: "Your desktops stay in order",
                      todoText: "macOS is reordering your desktops", button: "Keep Order Fixed") { board.app?.stopReordering() }
        }
    }

    private var permission: some View {
        Group2 {
            heading("See your groups in Mission Control",
                    "To draw a coloured outline around each group, DeskGroups needs to know where macOS puts each desktop. That takes the Accessibility permission.")
            StatusRow(done: board.canSeeMissionControl, doneText: "Accessibility is on",
                      todoText: "Accessibility is off", button: "Allow…") { board.app?.askForAccess() }
            VStack(alignment: .leading, spacing: 6) {
                fact("checkmark", "Optional. Groups, shortcuts, the lock and moving apps work without it.")
                fact("eye.slash", "DeskGroups never records your screen or what you type.")
                fact("wifi.slash", "It doesn't connect to the internet.")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func fact(_ icon: String, _ text: String) -> some View {
        Label { Text(text) } icon: { Image(systemName: icon).frame(width: 20) }
            .font(.callout)
            .foregroundColor(Sky.quiet)
    }

    private var lock: some View {
        Group2 {
            heading("Stay inside your group",
                    "With the lock on, an app that opens in another group can't pull you there: you are brought straight back. Your own swipes and clicks always work.")
            Toggle("Lock groups", isOn: Binding(get: { board.locked }, set: { board.app?.setLocked($0) }))
                .toggleStyle(.switch)
            VStack(alignment: .leading, spacing: 8) {
                key("⌃⌥1 to 9", "Go to a group")
                key("⌃⌥← →", "Move inside the group")
                key("⌃⌥B", "Go back to the last group")
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.1)))
        }
    }

    private func key(_ keys: String, _ text: String) -> some View {
        HStack {
            Text(keys).font(.system(.body, design: .rounded).bold()).frame(width: 100, alignment: .leading)
            Text(text)
        }
    }

    private var finish: some View {
        Group2 {
            heading("You're ready", "Name your groups and choose where each one starts. DeskGroups stays in the menu bar when you close its window.")
            Toggle("Open DeskGroups when I log in", isOn: Binding(
                get: { board.openAtLogin }, set: { _ in board.app?.toggleLogin() }))
        }
    }
}

/// A plain vertical stack. SwiftUI's own Group is hidden by the app's Group type.
private struct Group2<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View { VStack(spacing: 20) { content } }
}

private struct StatusRow: View {
    let done: Bool
    let doneText: String
    let todoText: String
    let button: String
    let action: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle.dashed")
                .font(.title2)
                .foregroundColor(done ? .green : .orange)
            Text(done ? doneText : todoText)
            Spacer()
            if !done { Button(button, action: action) }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.1)))
    }
}
