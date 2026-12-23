import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Widget bundle

@main
struct DeliveryStatLiveActivityBundle: WidgetBundle {
    var body: some Widget {
        ShiftLiveActivityWidget()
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
struct ShiftLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ShiftActivityAttributes.self) { context in
            ShiftLiveActivityCard(state: context.state)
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
                Image(systemName: "location.fill")
                    .foregroundStyle(AppTheme.green)
            } compactTrailing: {
                ShiftLiveActivityClock(state: context.state)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.textPrimary)
                    .frame(width: 54)
            } minimal: {
                Image(systemName: "location.fill")
                    .foregroundStyle(AppTheme.green)
            }
            .keylineTint(AppTheme.green)
        }
    }
}

private struct ShiftLiveActivityCard: View {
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
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

/// The three buttons of the card. They stay buttons (not Links): an
/// `AppIntent` button in a Live Activity runs without opening the app.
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
            action(
                StopShiftLiveActivityIntent(),
                title: "Leállítás",
                icon: "stop.fill",
                tint: AppTheme.danger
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
