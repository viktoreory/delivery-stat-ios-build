import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Timeline

struct DeliveryStatEntry: TimelineEntry {
    let date: Date
    let state: SharedState
}

struct DeliveryStatProvider: TimelineProvider {
    func placeholder(in context: Context) -> DeliveryStatEntry {
        DeliveryStatEntry(date: Date(), state: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (DeliveryStatEntry) -> Void) {
        completion(DeliveryStatEntry(date: Date(), state: SharedStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DeliveryStatEntry>) -> Void) {
        let entry = DeliveryStatEntry(date: Date(), state: SharedStore.load())
        completion(Timeline(entries: [entry], policy: .never))
    }
}

// MARK: - Widget view

struct DeliveryStatWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family

    let entry: DeliveryStatEntry

    private var state: SharedState { entry.state }
    private var isActive: Bool { state.activeShift != nil }

    /// `ShiftEngine.addEvent` needs a coordinate; without one the intent would
    /// silently do nothing, so the buttons stay disabled instead.
    private var canRecordOrder: Bool {
        guard isActive else { return false }
        if state.lastLocation != nil { return true }
        if let shift = state.activeShift {
            return !shift.points.isEmpty || shift.startCoordinate != nil
        }
        return false
    }

    private var canDropoff: Bool {
        guard canRecordOrder else { return false }
        return state.activeShift?.canDropoff ?? false
    }

    var body: some View {
        Group {
            if family == .systemMedium {
                mediumLayout
            } else {
                smallLayout
            }
        }
        .containerBackground(for: .widget) {
            ZStack {
                AppTheme.background

                LinearGradient(
                    colors: [
                        AppTheme.green.opacity(0.18),
                        Color.clear,
                        AppTheme.amber.opacity(0.10)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
    }

    // MARK: Small

    private var smallLayout: some View {
        VStack(alignment: .leading, spacing: 6) {
            header

            Spacer(minLength: 2)

            if let shift = state.activeShift {
                Text("Műszakban")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(AppTheme.green)

                Text(shift.startDate, style: .timer)
                    .font(.system(size: 25, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                HStack(spacing: 6) {
                    miniMetric(value: String(format: "%.1f", shift.distanceMeters / 1000), unit: "km")
                    miniMetric(value: "\(shift.dropCount)", unit: "leadás")
                    miniMetric(value: shift.hasPayout ? "\(shift.earnings)" : "—", unit: "Ft")
                }
            } else {
                Text("Készen állsz")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.textPrimary)

                Text("Indíts műszakot, és jelöld a rendeléseket.")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 2)

            HStack(spacing: 6) {
                iconButton(
                    ToggleShiftIntent(),
                    systemImage: isActive ? "stop.fill" : "play.fill",
                    tint: isActive ? AppTheme.danger : AppTheme.green
                )

                iconButton(
                    PickupIntent(),
                    systemImage: "shippingbox.fill",
                    tint: AppTheme.amber,
                    enabled: canRecordOrder
                )

                iconButton(
                    DropoffIntent(),
                    systemImage: "checkmark.circle.fill",
                    tint: AppTheme.green,
                    enabled: canDropoff
                )
            }
        }
        .padding(13)
    }

    // MARK: Medium

    private var mediumLayout: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 7) {
                header

                if let shift = state.activeShift {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(shift.startDate, style: .timer)
                            .font(.system(size: 25, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(AppTheme.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)

                        Text("\(shift.dropCount) leadás")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(AppTheme.green)
                    }

                    HStack(spacing: 14) {
                        labeledMetric(
                            value: String(format: "%.1f km", shift.distanceMeters / 1000),
                            label: "táv",
                            tint: AppTheme.green
                        )

                        labeledMetric(
                            value: shift.hasPayout ? AppFormat.money(shift.earnings) : "—",
                            label: "bevétel",
                            tint: AppTheme.amber
                        )
                    }
                } else {
                    Text("Készen állsz")
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.textPrimary)

                    Text("Indíts műszakot, majd jelöld a felvételeket és leadásokat.")
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(AppTheme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)
            }

            VStack(spacing: 6) {
                wideButton(
                    ToggleShiftIntent(),
                    title: isActive ? "Leállítás" : "Indítás",
                    systemImage: isActive ? "stop.fill" : "play.fill",
                    tint: isActive ? AppTheme.danger : AppTheme.green
                )

                HStack(spacing: 6) {
                    iconButton(
                        PickupIntent(),
                        systemImage: "shippingbox.fill",
                        tint: AppTheme.amber,
                        enabled: canRecordOrder
                    )

                    iconButton(
                        DropoffIntent(),
                        systemImage: "checkmark.circle.fill",
                        tint: AppTheme.green,
                        enabled: canDropoff
                    )
                }
            }
            .frame(width: 112)
        }
        .padding(14)
    }

    // MARK: Pieces

    private var header: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(isActive ? AppTheme.green : AppTheme.textTertiary)
                .frame(width: 7, height: 7)

            Text(isActive ? "MŰSZAK AKTÍV" : "DELIVERYSTAT")
                .font(.system(size: 8, weight: .bold, design: .rounded))
                .tracking(0.9)
                .foregroundStyle(isActive ? AppTheme.green : AppTheme.textTertiary)

            Spacer(minLength: 2)

            if isActive {
                Image(systemName: "location.fill")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(AppTheme.green.opacity(0.8))
            }
        }
    }

    private func miniMetric(value: String, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(AppTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Text(unit)
                .font(.system(size: 7, weight: .medium, design: .rounded))
                .foregroundStyle(AppTheme.textTertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func labeledMetric(value: String, label: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Text(label)
                .font(.system(size: 8, weight: .medium, design: .rounded))
                .foregroundStyle(AppTheme.textTertiary)
        }
    }

    private func iconButton<I: AppIntent>(
        _ intent: I,
        systemImage: String,
        tint: Color,
        enabled: Bool = true
    ) -> some View {
        Button(intent: intent) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(tint)
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(tint.opacity(0.16))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(tint.opacity(0.30), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
    }

    private func wideButton<I: AppIntent>(
        _ intent: I,
        title: String,
        systemImage: String,
        tint: Color
    ) -> some View {
        Button(intent: intent) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 10, weight: .bold))

                Text(title)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .lineLimit(1)
            }
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(tint.opacity(0.16))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(tint.opacity(0.30), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Widget

struct DeliveryStatWidget: Widget {
    let kind: String = SharedConfig.widgetKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: DeliveryStatProvider()) { entry in
            DeliveryStatWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("DeliveryStat")
        .description("Műszak indítása és rendelésjelölés egy érintéssel.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct DeliveryStatWidgetBundle: WidgetBundle {
    var body: some Widget {
        DeliveryStatWidget()
        ShiftLiveActivityWidget()
    }
}

// MARK: - Live Activity

/// Live Activity for the running shift (Dynamic Island + Lock Screen).
///
/// The card renders the `ContentState` the app pushes via `Activity.update(...)`;
/// the widget extension never reads the app's store, which is what makes it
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
