import MudletCore
import SwiftUI
import UIKit

/// The Extensions button the game screen places in its toolbar (Android's ScriptCommandsButton), while the profile's
/// packages added commands the GUI shows: a menu of them, nested by their menu paths as CommandMenu lists them. A tap
/// sends activateCommand. A checkable command has a checkmark while checked, a disabled one is greyed out, and one that
/// pulses says it needs attention, as the button does then. `enabled` is false while no engine can be told.
struct CommandsMenu: View {
    let session: ScriptWindowsSession
    var enabled = true
    @State private var images = EngineImages()
    @Environment(\.displayScale) private var displayScale

    /// Whether the button shows: the profile's packages added commands the GUI shows
    static func shown(_ session: ScriptWindowsSession) -> Bool {
        !MudletCore.CommandMenu.of(session.commands).isEmpty
    }

    var body: some View {
        let entries = MudletCore.CommandMenu.of(session.commands)
        if !entries.isEmpty {
            let pulsing = session.commands.contains { $0.pulse && ($0.onMenu || $0.onToolbar) }
            let title = pulsing ? Text(.commandsMenuAttention) : Text(.commandsMenu)
            Menu {
                CommandEntries(entries: entries, images: images, enabled: enabled) { [session] command in
                    session.activateCommand(command.id)
                }
            } label: {
                Label {
                    title
                } icon: {
                    Image(systemName: "puzzlepiece.extension")
                        .overlay(alignment: .topTrailing) {
                            if pulsing {
                                // Padding, unlike an offset, has its trailing side on the left in right to left
                                Circle().fill(.red).frame(width: 8, height: 8).padding([.top, .trailing], -3)
                            }
                        }
                }
            }
            .help(title)
            .task(id: EngineImages.Request(paths: [session.commands.map(\.icon)], enabled: enabled)) {
                images.load(
                    session.commands.map(\.icon), from: session, iconSide: BarMetrics.icon, scale: displayScale)
            }
        }
    }
}

/// A menu's commands and submenus; activate gets the command picked
private struct CommandEntries: View {
    let entries: [CommandEntry]
    let images: EngineImages
    let enabled: Bool
    let activate: @MainActor @Sendable (AddonCommandInfo) -> Void

    var body: some View {
        ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
            switch entry {
            case .submenu(let name, let inner):
                Menu {
                    CommandEntries(entries: inner, images: images, enabled: enabled, activate: activate)
                } label: {
                    Text(verbatim: name)
                }
            case .command(let command):
                CommandItem(command: command, icon: images.icon(command.icon), activate: activate)
                    .disabled(!enabled || !command.enabled)
            }
        }
    }
}

/// A command of the menu: its icon, its name, and under it its tool tip and whether it needs attention; a checkable
/// one is a toggle, with a checkmark while checked
private struct CommandItem: View {
    let command: AddonCommandInfo
    let icon: UIImage?
    let activate: @MainActor @Sendable (AddonCommandInfo) -> Void

    var body: some View {
        if command.checkable {
            Toggle(
                isOn: Binding(
                    get: { [command] in command.checked }, set: { [activate, command] _ in activate(command) })
            ) {
                label
            }
        } else {
            Button {
                activate(command)
            } label: {
                label
            }
        }
    }

    // A menu's entry shows a second line of text under its title
    private var label: some View {
        Label {
            Text(verbatim: command.name)
            if command.pulse {
                command.tooltip.isEmpty
                    ? Text(.commandsNeedsAttention) : Text(.commandsNeedsAttentionTooltip(command.tooltip))
            } else if !command.tooltip.isEmpty {
                Text(verbatim: command.tooltip)
            }
        } icon: {
            if let icon {
                Image(uiImage: icon)
            } else if command.pulse {
                Image(systemName: "exclamationmark.circle")
            }
        }
    }
}

/// The keyboard shortcuts of the commands packages added, where CommandShortcut reads one and the app does not hold
/// it (CommandShortcut.takenByTheApp), as buttons no one sees that
/// run them: a shortcut on an entry of CommandsMenu is only there while its menu is open, and the GUI's work wherever
/// its focus is. ButtonBarsView holds them, with the game area. The system's list of shortcuts names each by its
/// command.
struct CommandShortcuts: View {
    let session: ScriptWindowsSession
    let enabled: Bool

    /// The commands with a shortcut of their own: the first on each key, where two packages give the same one, so
    /// that one key runs one command
    private var keyed: [AddonCommandInfo] {
        var seen: Set<CommandShortcut> = []
        return session.commands.filter { command in
            guard command.onMenu, let shortcut = CommandShortcut.of(command.shortcut), !shortcut.takenByTheApp else {
                return false
            }
            return seen.insert(shortcut).inserted
        }
    }

    var body: some View {
        ZStack {
            ForEach(keyed, id: \.id) { command in
                if let shortcut = CommandShortcut.of(command.shortcut), !shortcut.takenByTheApp {
                    Button {
                        session.activateCommand(command.id)
                    } label: {
                        Text(verbatim: command.name)
                    }
                    .keyboardShortcut(shortcut.key.equivalent, modifiers: shortcut.held.eventModifiers)
                    .disabled(!enabled || !command.enabled)
                }
            }
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension CommandShortcut.Key {
    fileprivate var equivalent: KeyEquivalent {
        switch self {
        case .character(let character): KeyEquivalent(character)
        case .upArrow: .upArrow
        case .downArrow: .downArrow
        case .leftArrow: .leftArrow
        case .rightArrow: .rightArrow
        case .escape: .escape
        case .delete: .delete
        case .deleteForward: .deleteForward
        case .home: .home
        case .end: .end
        case .pageUp: .pageUp
        case .pageDown: .pageDown
        case .tab: .tab
        case .space: .space
        case .returnKey: .return
        }
    }
}

extension HardwareKeys.Held {
    fileprivate var eventModifiers: EventModifiers {
        var modifiers: EventModifiers = []
        if contains(.shift) { modifiers.insert(.shift) }
        if contains(.control) { modifiers.insert(.control) }
        if contains(.alt) { modifiers.insert(.option) }
        if contains(.command) { modifiers.insert(.command) }
        return modifiers
    }
}
