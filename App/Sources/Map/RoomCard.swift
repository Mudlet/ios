import MudletCore
import SwiftUI

/// The room the player picked on the map: its name, its area and number, how far it is, its exits, each a button that
/// shows the room it leads to, and Walk here, off where there is no way or the player is there. VoiceOver reads it out
/// as it comes. It scrolls past the height it is given, but for Walk here on a phone on its side, and another room shows
/// from its top.
struct RoomCard: View {
    let room: RoomDetails
    let model: AppMapModel
    /// On a phone on its side: Walk here under what scrolls, in sight however long the room's name is
    var walkStays = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // Larger, over Walk here the card has no room for them on a phone on its side
        let largest = walkStays ? DynamicTypeSize.xxLarge : .accessibility5
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    // Aligned by the first line, Close adds height over the name, which a phone on its side has little of
                    HStack(alignment: walkStays ? .top : .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Group {
                                if room.name.isEmpty {
                                    Text(.roomUnnamed(room.id))
                                } else {
                                    Text(verbatim: room.name)
                                }
                            }
                            .font(.headline)
                            Text(.roomPlace(room.area, room.id))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Text(distance)
                                .font(.subheadline)
                        }
                        .accessibilityElement(children: .combine)
                        Spacer(minLength: 0)
                        Button {
                            model.rooms.close()
                        } label: {
                            Label {
                                Text(.roomClose)
                            } icon: {
                                Image(systemName: "xmark.circle.fill")
                            }
                            .labelStyle(.iconOnly)
                            .font(.title2)
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                            .contentShape(.hoverEffect, Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    .dynamicTypeSize(...largest)
                    if !room.exits.isEmpty {
                        // At the accessibility sizes the exits go one under another, as a row would hide most of them
                        if dynamicTypeSize.isAccessibilitySize {
                            VStack(alignment: .leading) { exitButtons }
                        } else {
                            ScrollView(.horizontal) {
                                HStack { exitButtons }
                            }
                            .scrollIndicators(.hidden)
                        }
                    }
                    if !walkStays { walkButton }
                    if model.frame?.viewOnly == false {
                        RoomEditActions(room: room, model: model)
                    }
                }
                .padding()
            }
            // Another room is shown from its top, not scrolled as far as the last one was
            .id(room.id)
            .scrollBounceBehavior(.basedOnSize)
            if walkStays {
                walkButton
                    .dynamicTypeSize(...largest)
                    .padding(.horizontal)
                    .padding(.bottom, 8)
            }
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private var walkButton: some View {
        Button {
            model.walk(room.id)
        } label: {
            Label {
                Text(.roomWalk)
            } icon: {
                Image(systemName: "figure.walk")
            }
            .frame(minHeight: 44)
        }
        .buttonStyle(.borderedProminent)
        .disabled(room.steps <= 0)
    }

    private var exitButtons: some View {
        ForEach(room.exits, id: \.direction) { exit in
            Button {
                model.run { () throws(EngineRefusal) in try model.rooms.ask(exit.to) }
            } label: {
                Text(exitLabel(exit))
            }
            .buttonStyle(.bordered)
        }
    }

    private var distance: LocalizedStringResource { Self.distance(steps: room.steps) }

    /// How far a room is: here, no way there, or its steps
    nonisolated static func distance(steps: Int) -> LocalizedStringResource {
        if steps == 0 { return .roomHere }
        if steps < 0 { return .roomNoWay }
        return .roomSteps(steps)
    }

    private func exitLabel(_ exit: RoomExitInfo) -> LocalizedStringResource {
        let name = exit.toName.isEmpty ? String(localized: .roomUnnamed(exit.to)) : exit.toName
        let way = Self.way(exit.direction).map { String(localized: $0) } ?? exit.direction
        return exit.locked ? .roomExitLocked(way, name) : .roomExit(way, name)
    }

    /// One of the twelve directions as the engine names them, in words; nil for a special exit, whose command is its name
    nonisolated static func way(_ direction: String) -> LocalizedStringResource? {
        switch direction {
        case "n": .exitNorth
        case "ne": .exitNortheast
        case "e": .exitEast
        case "se": .exitSoutheast
        case "s": .exitSouth
        case "sw": .exitSouthwest
        case "w": .exitWest
        case "nw": .exitNorthwest
        case "up": .exitUp
        case "down": .exitDown
        case "in": .exitIn
        case "out": .exitOut
        default: nil
        }
    }
}
