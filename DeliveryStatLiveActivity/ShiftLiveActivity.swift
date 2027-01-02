import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Extension entry point

@main
struct DeliveryStatLiveActivityBundle: WidgetBundle {
    var body: some Widget {
        ShiftLiveActivity()
    }
}

// MARK: - Live Activity

/// Live Activity for the running shift (Dynamic Island + Lock Screen).
///
/// The card renders the `ContentState` the app pushes via `Activity.update(...)`;
/// the Live Activity extension never reads the app's store, which is what makes it
/// work without an App Group. The buttons use `LiveActivityIntent`s: those run
/// in the app's process, not in the extension, so they can write the app's own
/// store directly (#43 follow-up).
struct ShiftLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ShiftActivityAttributes.self) { context in
            ShiftLiveActivityContent(state: context.state)
                .activityBackgroundTint(AppTheme.background)
                .activitySystemActionForegroundColor(AppTheme.textPrimary)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label {
                        Text("Műszak")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                    } icon: {
                        Image(systemName: "location.fill")
                    }
                    .foregroundStyle(AppTheme.green)
                }

                DynamicIslandExpandedRegion(.trailing) {
                    ShiftLiveActivityClock(state: context.state)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(AppTheme.textPrimary)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        ShiftLiveActivityStats(state: context.state)

                        if context.state.endedAt == nil {
                            ShiftLiveActivityActions(state: context.state, compact: true)
                        }
                    }
                }
            } compactLeading: {
                ShiftLiveActivityCompactStats(state: context.state)
            } compactTrailing: {
                ShiftLiveActivityCompactClock(state: context.state)
            } minimal: {
                ShiftLiveActivityMinimal(state: context.state)
            }
            .keylineTint(AppTheme.green)
        }
        .supplementalActivityFamilies([.small])
    }
}

/// Picks the Lock Screen/StandBy card or the compact small-family card used on
/// Apple Watch Smart Stack and the CarPlay dashboard.
private struct ShiftLiveActivityContent: View {
    @Environment(\.activityFamily) private var activityFamily
    let state: ShiftActivityAttributes.ContentState

    var body: some View {
        if activityFamily == .small {
            ShiftLiveActivitySmallCard(state: state)
        } else {
            ShiftLiveActivityCard(state: state)
        }
    }
}

private struct ShiftLiveActivityCard: View {
    @Environment(\.showsWidgetContainerBackground) private var showsWidgetContainerBackground
    let state: ShiftActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Label {
                    Text(state.endedAt == nil ? "Műszak folyamatban" : "Műszak lezárva")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                } icon: {
                    Image(systemName: "location.fill")
                }
                .foregroundStyle(AppTheme.green)

                Spacer(minLength: 8)

                ShiftLiveActivityClock(state: state)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.textPrimary)
            }

            ShiftLiveActivityStats(state: state)

            if state.endedAt == nil {
                ShiftLiveActivityActions(state: state, compact: false)
                    .padding(.top, 2)
            }
        }
        .padding(.horizontal, showsWidgetContainerBackground ? 16 : 22)
        .padding(.vertical, showsWidgetContainerBackground ? 12 : 16)
    }
}

/// Small supplemental family card for Apple Watch Smart Stack and CarPlay.
private struct ShiftLiveActivitySmallCard: View {
    let state: ShiftActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: "location.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(AppTheme.green)

                Text(state.endedAt == nil ? "Műszak" : "Lezárva")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.green)
                    .lineLimit(1)

                Spacer(minLength: 2)

                ShiftLiveActivityClock(state: state)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)
            }

            HStack(spacing: 6) {
                smallStat(
                    icon: "road.lanes",
                    value: AppFormat.km(state.distanceMeters),
                    tint: AppTheme.textPrimary
                )
                smallStat(icon: "bag.fill", value: "\(state.pickups)", tint: AppTheme.amber)
                smallStat(
                    icon: "checkmark.circle.fill",
                    value: "\(state.dropoffs)",
                    tint: AppTheme.green
                )
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private func smallStat(icon: String, value: String, tint: Color) -> some View {
        HStack(spacing: 2) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(tint)

            Text(value)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(AppTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }
}

/// The two buttons of the card: pickup and drop-off. They stay buttons (not
/// Links): an `AppIntent` button in a Live Activity runs without opening the
/// app. Stopping the shift is intentionally not available here – it would
/// close the shift with a single accidental tap; the main app's slide
/// confirmation handles that.
private struct ShiftLiveActivityActions: View {
    let state: ShiftActivityAttributes.ContentState
    var compact: Bool

    var body: some View {
        HStack(spacing: compact ? 6 : 8) {
            action(
                PickupLiveActivityIntent(),
                title: "Felvétel",
                icon: "bag.fill",
                tint: AppTheme.amber
            )
            action(
                DropoffLiveActivityIntent(),
                title: "Leadás",
                icon: "checkmark.circle.fill",
                tint: AppTheme.green,
                enabled: state.canDropoff
            )
        }
    }

    private func action<I: AppIntent>(
        _ intent: I,
        title: String,
        icon: String,
        tint: Color,
        enabled: Bool = true
    ) -> some View {
        Button(intent: intent) {
            if compact {
                Label(title, systemImage: icon)
                    .labelStyle(.iconOnly)
                    .font(.system(size: 15, weight: .bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
            } else {
                Label(title, systemImage: icon)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
        }
        .buttonStyle(.bordered)
        .tint(tint)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }
}

/// Elapsed time while running (a system-driven timer, no app updates needed),
/// a static length once the shift has ended.
private struct ShiftLiveActivityClock: View {
    let state: ShiftActivityAttributes.ContentState

    var body: some View {
        if let endedAt = state.endedAt {
            Text(AppFormat.shortDuration(endedAt.timeIntervalSince(state.startedAt)))
        } else {
            Text(state.startedAt, style: .timer)
        }
    }
}

/// Collapsed Dynamic Island leading view: the traveled distance on top, the
/// pickup and drop-off counters underneath, so the key shift numbers stay
/// visible while the island is collapsed (#32). In a width-limited Dynamic
/// Island (landscape, multiple activities) it falls back to the distance icon.
private struct ShiftLiveActivityCompactStats: View {
    @Environment(\.isDynamicIslandLimitedInWidth) private var isLimitedWidth
    let state: ShiftActivityAttributes.ContentState

    var body: some View {
        if isLimitedWidth {
            Image(systemName: "road.lanes")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppTheme.green)
                .accessibilityLabel(AppFormat.km(state.distanceMeters))
        } else {
            fullStats
        }
    }

    private var fullStats: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 2) {
                Image(systemName: "road.lanes")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(AppTheme.green)

                Text(AppFormat.km(state.distanceMeters))
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            HStack(spacing: 4) {
                compactCounter(icon: "bag.fill", value: state.pickups, tint: AppTheme.amber)
                compactCounter(icon: "checkmark.circle.fill", value: state.dropoffs, tint: AppTheme.green)
            }
        }
        .frame(width: 54, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(AppFormat.km(state.distanceMeters)), \(state.pickups) felvétel, \(state.dropoffs) leadás"
        )
    }

    private func compactCounter(icon: String, value: Int, tint: Color) -> some View {
        HStack(spacing: 2) {
            Image(systemName: icon)
                .font(.system(size: 8, weight: .semibold))
                .foregroundStyle(tint)

            Text("\(value)")
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(AppTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}

/// Collapsed Dynamic Island trailing clock. In a width-limited Dynamic Island
/// the text clock is replaced by an icon; the accessibility label keeps the
/// shift state readable to VoiceOver.
private struct ShiftLiveActivityCompactClock: View {
    @Environment(\.isDynamicIslandLimitedInWidth) private var isLimitedWidth
    let state: ShiftActivityAttributes.ContentState

    var body: some View {
        if isLimitedWidth {
            Image(systemName: "timer")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppTheme.textPrimary)
                .accessibilityLabel(state.endedAt == nil ? "Műszak folyamatban" : "Műszak lezárva")
        } else {
            ShiftLiveActivityClock(state: state)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(AppTheme.textPrimary)
                .frame(width: 54)
        }
    }
}

/// Minimal Dynamic Island view (multiple active activities): show the
/// completed drop-offs instead of a generic location icon. A width-limited
/// island keeps only the icon.
private struct ShiftLiveActivityMinimal: View {
    @Environment(\.isDynamicIslandLimitedInWidth) private var isLimitedWidth
    let state: ShiftActivityAttributes.ContentState

    var body: some View {
        if isLimitedWidth {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(AppTheme.green)
                .accessibilityLabel("\(state.dropoffs) leadás")
        } else {
            HStack(spacing: 2) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(AppTheme.green)

                Text("\(state.dropoffs)")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(state.dropoffs) leadás")
        }
    }
}

private struct ShiftLiveActivityStats: View {
    let state: ShiftActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 12) {
            stat(icon: "road.lanes", value: AppFormat.km(state.distanceMeters), tint: AppTheme.textPrimary)
            stat(icon: "bag.fill", value: "\(state.pickups)", tint: AppTheme.amber)
            stat(icon: "checkmark.circle.fill", value: "\(state.dropoffs)", tint: AppTheme.green)

            if let lastEvent = state.lastEvent {
                Text(lastEvent)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer(minLength: 0)
        }
    }

    private func stat(icon: String, value: String, tint: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)

            Text(value)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(AppTheme.textPrimary)
        }
    }
}
