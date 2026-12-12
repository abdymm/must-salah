#if DEBUG
import Foundation
import SwiftUI

/// Debug-only controls under the sky: drag to any time of today, or jump to a scene.
/// Text is verbatim so none of it ends up in the String Catalog.
struct SkySimulator: View {
    @Environment(PrayerStore.self) private var store
    /// Set while dragging, so only the sky follows the slider. The store's clock moves on release,
    /// because that also reschedules the notifications.
    @Binding var previewDate: Date?
    /// Plays the opening glide again.
    let replay: () -> Void

    private struct Scene: Identifiable {
        let name: String
        let date: Date
        var id: String { name }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Slider(value: minutes, in: 0...1439, onEditingChanged: { isEditing in
                    if !isEditing { applyPreview() }
                })
                Text(verbatim: Fmt.time(previewDate ?? store.now))
                    .font(.caption)
                    .monospacedDigit()
            }
            HStack(spacing: 4) {
                ForEach(scenes) { scene in
                    Button {
                        store.simulate(scene.date)
                        replay()
                    } label: {
                        Text(verbatim: scene.name)
                    }
                }
                Spacer(minLength: 4)
                Button(action: replay) {
                    Image(systemName: "arrow.counterclockwise")
                }
            }
            .controlSize(.small)
            HStack(spacing: 4) {
                ForEach(prayers) { scene in
                    Button {
                        store.simulate(scene.date)
                        replay()
                    } label: {
                        Text(verbatim: scene.name)
                    }
                }
            }
            .controlSize(.small)
            HStack(spacing: 4) {
                Text(verbatim: "Ramadan").font(.caption)
                // The sahur reminder arrives 5 seconds later.
                ramadanButton("Sahur") { $0.first { $0.name == .imsak }?.date.addingTimeInterval(-NotificationService.sahurLead - 5) }
                ramadanButton("Imsak") { $0.first { $0.name == .imsak }?.date.addingTimeInterval(4 * 60) }
                ramadanButton("Fasting") { $0.first { $0.name == .dzuhur }?.date.addingTimeInterval(60 * 60) }
                ramadanButton("Before iftar") { $0.first { $0.name == .maghrib }?.date.addingTimeInterval(-15 * 60) }
                ramadanButton("Iftar") { $0.first { $0.name == .maghrib }?.date.addingTimeInterval(5 * 60) }
            }
            .controlSize(.small)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.purple.opacity(0.12)))
    }

    /// Minutes since midnight of the simulated day.
    private var minutes: Binding<Double> {
        Binding(
            get: {
                let date = previewDate ?? store.now
                return date.timeIntervalSince(Calendar.current.startOfDay(for: date)) / 60
            },
            set: { value in
                let midnight = Calendar.current.startOfDay(for: store.now)
                previewDate = midnight.addingTimeInterval(value.rounded() * 60)
            }
        )
    }

    private func applyPreview() {
        guard let date = previewDate else { return }
        store.simulate(date)
        previewDate = nil
    }

    /// Times are taken from the day's real prayer times, so each button always lands in its scene.
    private var scenes: [Scene] {
        guard let subuh = time(of: .subuh),
              let syuruk = time(of: .syuruk),
              let ashar = time(of: .ashar),
              let maghrib = time(of: .maghrib),
              let isya = time(of: .isya)
        else { return [] }
        return [
            Scene(name: "Dawn", date: between(subuh, syuruk, 0.6)),
            Scene(name: "Day", date: between(syuruk, ashar, 0.45)),
            Scene(name: "Golden", date: between(ashar, maghrib, 0.6)),
            Scene(name: "Sunset", date: between(maghrib, isya, 0.2)),
            Scene(name: "Night", date: isya.addingTimeInterval(90 * 60)),
        ]
    }

    /// Five minutes into each prayer, so its animation shows but the adhan doesn't play.
    private var prayers: [Scene] {
        guard let subuh = time(of: .subuh),
              let dzuhur = time(of: .dzuhur),
              let ashar = time(of: .ashar),
              let maghrib = time(of: .maghrib),
              let isya = time(of: .isya)
        else { return [] }

        // 1 = Sunday … 6 = Friday. Dzuhur skips Friday; Jumat goes to the next one.
        let weekday = Calendar.current.component(.weekday, from: dzuhur)
        let daysToFriday = (6 - weekday + 7) % 7
        let times: [(name: String, date: Date)] = [
            (name: "Subuh", date: subuh),
            (name: "Dzuhur", date: adding(days: weekday == 6 ? 1 : 0, to: dzuhur)),
            (name: "Jumat", date: adding(days: daysToFriday, to: dzuhur)),
            (name: "Ashar", date: ashar),
            (name: "Maghrib", date: maghrib),
            (name: "Isya", date: isya),
        ]
        return times.map { Scene(name: $0.name, date: $0.date.addingTimeInterval(5 * 60)) }
    }

    /// Jumps to a moment on day 12 of the next Ramadan.
    private func ramadanButton(_ name: String, at moment: @escaping ([PrayerTime]) -> Date?) -> some View {
        Button {
            let settings = store.settings
            let day = (0..<400).lazy
                .map { adding(days: $0, to: store.now) }
                .first { HijriDate.ramadanDay(on: $0, adjustment: settings.hijriAdjustment) == 12 }
            guard let day else { return }
            let times = PrayerCalculator.times(for: day, coordinate: settings.coordinate, offsets: settings.offsets)
            guard let date = moment(times) else { return }
            store.simulate(date)
            replay()
        } label: {
            Text(verbatim: name)
        }
    }

    private func adding(days: Int, to date: Date) -> Date {
        Calendar.current.date(byAdding: .day, value: days, to: date) ?? date
    }

    private func time(of name: PrayerName) -> Date? {
        store.today.first { $0.name == name }?.date
    }

    private func between(_ start: Date, _ end: Date, _ fraction: Double) -> Date {
        start.addingTimeInterval(end.timeIntervalSince(start) * fraction)
    }
}
#endif
