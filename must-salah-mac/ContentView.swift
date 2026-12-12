import AppKit
import StoreKit
import SwiftUI

/// The dropdown panel shown when clicking the menu bar item.
struct ContentView: View {
    @Environment(PrayerStore.self) private var store
    @Environment(\.requestReview) private var requestReview
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Real time the panel opened, which starts the sky animation. Nil while closed, which pauses it.
    @State private var openedAt: Date?
    #if DEBUG
    /// Time under the sky simulator's slider while it's being dragged.
    @State private var previewDate: Date?
    @AppStorage("debugSkySimulator") private var showsSkySimulator = true
    #endif

    var body: some View {
        Group {
            if store.showingSettings {
                FittingScrollView { SettingsView() }
                    .padding(14)
            } else {
                mainPanel
            }
        }
        .frame(width: 420)
        // Clicking the menu bar icon stops a playing adhan.
        .onAppear {
            openedAt = Date()
            store.stopAdhan()
            ReviewPrompt.recordOpen()
            Task { await store.refreshNotificationStatus() }
        }
        .task(id: openedAt) { await askForReviewIfDue() }
        .onDisappear {
            openedAt = nil
            store.showingSettings = false
            #if DEBUG
            previewDate = nil
            #endif
        }
    }

    /// Waits until the panel has been open for a moment. Never near a prayer time or over Settings.
    /// Closing the panel cancels it.
    private func askForReviewIfDue() async {
        guard openedAt != nil, ReviewPrompt.isDue else { return }
        try? await Task.sleep(for: .seconds(3))
        guard !Task.isCancelled, !store.showingSettings, case .idle? = store.state else { return }
        ReviewPrompt.markAsked()
        requestReview()
    }

    private var mainPanel: some View {
        // The sky runs to the panel's edges; everything below it keeps a margin.
        VStack(spacing: 0) {
            header
            details
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 12) {
            #if DEBUG
            if showsSkySimulator {
                SkySimulator(previewDate: $previewDate, replay: { openedAt = Date() })
            }
            #endif

            if let fasting = store.fastingStatus {
                HStack(spacing: 6) {
                    Image(systemName: "moon.stars.fill").foregroundStyle(.orange)
                    Text(fasting.title).fontWeight(.medium)
                    Spacer(minLength: 8)
                    if let detail = fasting.detail {
                        Text(detail).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                .font(.callout)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.12)))
            }

            if store.isAdhanPlaying {
                Button {
                    store.stopAdhan()
                } label: {
                    Label("Stop Adhan", systemImage: "stop.fill").frame(maxWidth: .infinity)
                }
                .controlSize(.large)
            }

            if store.isSimulating {
                HStack(spacing: 8) {
                    Image(systemName: "flask.fill").foregroundStyle(.purple)
                    Text("Simulated time · \(Fmt.time(store.now))")
                        .font(.caption)
                        .monospacedDigit()
                    Spacer(minLength: 4)
                    Button("Reset") { store.resetSimulation() }
                        .controlSize(.small)
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.purple.opacity(0.12)))
            }

            if store.notificationsDenied {
                HStack(spacing: 8) {
                    Image(systemName: "bell.slash.fill").foregroundStyle(.orange)
                    Text("Notifications are off, so you won't get prayer alerts.")
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button("Turn On") { store.openNotificationSettings() }
                        .controlSize(.small)
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.12)))
            }

            let displayed = store.displayedTimes
            HStack(spacing: 4) {
                Text(displayed.label.uppercased())
                    .font(.caption2.weight(.semibold))
                Link(destination: PrayerCalculator.sourceURL) {
                    Image(systemName: "info.circle")
                        .font(.caption)
                }
                .help("Calculated on your Mac using the \(PrayerCalculator.methodName) method (Subuh 20°, Isya 18°). Click to compare with the official Kemenag schedule.")
            }
            .foregroundStyle(.secondary)
            HStack(spacing: 4) {
                ForEach(displayed.times) { PrayerColumn(prayer: $0) }
            }

            Divider()
            footer
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text(headline)
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                    // Digits roll down instead of jumping.
                    .contentTransition(reduceMotion ? .identity : .numericText(countsDown: true))
                    .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: headline)
                Spacer(minLength: 8)
                Label(store.settings.cityName, systemImage: "location.fill")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            if let subheadline {
                Text(subheadline)
                    .font(.callout).foregroundStyle(.white.opacity(0.9)).monospacedDigit()
            }
            Spacer(minLength: 0)
            Label {
                Text(verbatim: "\(Fmt.gregorian(store.now)) · \(Fmt.hijri(HijriDate.adjusted(store.now, by: store.settings.hijriAdjustment)))")
            } icon: {
                Image(systemName: "calendar")
            }
                .font(.caption)
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(1)
        }
        // White text in light and dark mode: the sky has its own colours.
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 7)
        .frame(height: SkyScene.height)
        .background {
            SkyScene(
                moment: skyMoment,
                openedAt: openedAt,
                prayer: store.state?.active.flatMap { PrayerScene(prayer: $0) },
                ramadan: store.ramadanScene
            )
        }
        .clipped()
    }

    private var skyMoment: SkyMoment {
        #if DEBUG
        let now = previewDate ?? store.now
        #else
        let now = store.now
        #endif
        return SkyMoment(now: now, today: store.today, tomorrow: store.tomorrow)
    }

    private var headline: String {
        switch store.state {
        case .idle(let next):
            let title = store.countdownTitle(for: next)
            let remaining = Fmt.hoursMinutes(next.date.timeIntervalSince(store.now))
            return String(localized: "\(title) in \(remaining)")
        case .approaching(let next):
            let title = store.countdownTitle(for: next)
            let remaining = Fmt.minutesSeconds(next.date.timeIntervalSince(store.now))
            return String(localized: "\(title) in \(remaining)")
        case .active(let current):
            return String(localized: "It's \(current.title) time")
        case nil:
            return "Must Salah"
        }
    }

    private var subheadline: String? {
        switch store.state {
        case .idle(let next), .approaching(let next):
            let time = Fmt.time(next.date)
            return String(localized: "at \(time)")
        case .active(let current):
            let elapsed = Fmt.hoursMinutes(store.now.timeIntervalSince(current.date), rounding: .down)
            return String(localized: "Started \(elapsed) ago")
        case nil:
            return nil
        }
    }

    private var footer: some View {
        HStack {
            Text(PrayerCalculator.methodName).font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button {
                store.showingSettings = true
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)
            .help("Settings")
            Button("Quit") { NSApp.terminate(nil) }
                .buttonStyle(.borderless)
        }
    }
}

private struct PrayerColumn: View {
    @Environment(PrayerStore.self) private var store
    let prayer: PrayerTime

    private var isActive: Bool { store.state?.active == prayer }
    private var isNext: Bool { store.state?.next == prayer }
    private var isPast: Bool { prayer.date <= store.now && !isActive }
    private var isHighlighted: Bool { isActive || isNext }

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: prayer.name.icon)
                .font(.system(size: 16))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(isActive ? Color.green : isNext ? Color.accentColor : Color.secondary)
                .frame(height: 20)
            Text(prayer.title)
                .font(.system(size: 11, weight: isHighlighted ? .semibold : .regular))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(Fmt.time(prayer.date))
                .font(.system(size: 13, weight: isHighlighted ? .semibold : .medium))
                .monospacedDigit()
        }
        .foregroundStyle(isPast ? Color.secondary : Color.primary)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isActive ? Color.green.opacity(0.15) : isNext ? Color.accentColor.opacity(0.15) : Color.clear)
        )
    }
}
