import Foundation

/// `automatic` follows the Hijri date. `on` also works outside Ramadan, e.g. for voluntary fasts.
enum RamadanMode: String, CaseIterable {
    case automatic, on, off
}

enum HijriDate {
    private static let calendar = Calendar(identifier: .islamicUmmAlQura)

    /// The day of Ramadan (1...30) for the fast on `date`, or nil outside Ramadan.
    /// `adjustment` is the user's day correction, for when the local announcement differs from Umm al-Qura.
    static func ramadanDay(on date: Date, adjustment: Int) -> Int? {
        let components = calendar.dateComponents([.month, .day], from: adjusted(date, by: adjustment))
        return components.month == 9 ? components.day : nil
    }

    static func adjusted(_ date: Date, by days: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: days, to: date) ?? date
    }
}

/// The panel's Ramadan row.
struct FastingStatus {
    /// "Ramadan day 12", "Fasting" or "Ramadan starts tomorrow".
    let title: String
    /// "Iftar in 3h 20m". Nil when the headline above already shows the same countdown.
    let detail: String?
}

/// The sky's Ramadan decoration. Progress runs 0 → 1 through that moment.
enum RamadanScene: Equatable {
    /// Any other time: lanterns and a sleeping village.
    case ambient
    /// The last hour before Imsak: the village's windows light up.
    case sahur(progress: Double)
    /// Imsak → Subuh: the lights dim, and a line of light appears on the horizon.
    case imsak(progress: Double)
    /// The last 30 minutes before Maghrib: the hanging lanterns light one by one.
    case beforeIftar(progress: Double)
    /// The first 30 minutes after Maghrib: everything glows, and sky lanterns rise.
    case iftar
}

extension PrayerStore {
    func isFasting(on date: Date) -> Bool {
        switch settings.ramadanMode {
        case .automatic: HijriDate.ramadanDay(on: date, adjustment: settings.hijriAdjustment) != nil
        case .on: true
        case .off: false
        }
    }

    /// The Imsak times that get a sahur reminder and the Imsak alerts.
    var sahurReminderTimes: [PrayerTime] {
        guard settings.sahurReminders else { return [] }
        return (today + tomorrow).filter { $0.name == .imsak && isFasting(on: $0.date) }
    }

    /// What the menu bar counts down to: the five prayers, plus Imsak on fasting days.
    /// Imsak never becomes "active": Subuh is 10 minutes later, and approaching takes priority.
    var countdownTimes: [PrayerTime] {
        (today + tomorrow).filter { time in
            time.name.isPrayer || (time.name == .imsak && isFasting(on: time.date))
        }
    }

    /// On fasting days, the countdown to Maghrib is the countdown to iftar.
    func countdownTitle(for next: PrayerTime) -> String {
        next.name == .maghrib && isFasting(on: next.date) ? String(localized: "Iftar") : next.title
    }

    var fastingStatus: FastingStatus? {
        guard let imsak = today.first(where: { $0.name == .imsak }),
              let subuh = today.first(where: { $0.name == .subuh }),
              let maghrib = today.first(where: { $0.name == .maghrib })
        else { return nil }
        let nextImsak = tomorrow.first { $0.name == .imsak && isFasting(on: $0.date) }

        guard isFasting(on: now) else {
            // The evening before the first fast.
            guard let nextImsak, now >= maghrib.date else { return nil }
            return FastingStatus(title: String(localized: "Ramadan starts tomorrow"), detail: countdown(to: nextImsak))
        }

        let title: String
        if let day = HijriDate.ramadanDay(on: now, adjustment: settings.hijriAdjustment) {
            let number = String(day)
            title = String(localized: "Ramadan day \(number)")
        } else {
            title = String(localized: "Fasting")
        }

        let detail: String?
        if now < imsak.date {
            detail = countdown(to: imsak)
        } else if now < subuh.date {
            detail = nil // the headline is counting down to Subuh
        } else if now < maghrib.date {
            detail = countdown(to: maghrib)
        } else if now.timeIntervalSince(maghrib.date) < MenuBarState.activeWindow {
            detail = String(localized: "Time to break your fast")
        } else {
            detail = nextImsak.flatMap { countdown(to: $0) }
        }
        return FastingStatus(title: title, detail: detail)
    }

    /// Nil when there's nothing Ramadan to show.
    var ramadanScene: RamadanScene? {
        guard fastingStatus != nil else { return nil }
        guard isFasting(on: now),
              let imsak = today.first(where: { $0.name == .imsak })?.date,
              let subuh = today.first(where: { $0.name == .subuh })?.date,
              let maghrib = today.first(where: { $0.name == .maghrib })?.date
        else { return .ambient }

        let sahur = imsak.addingTimeInterval(-60 * 60)
        let nearIftar = maghrib.addingTimeInterval(-30 * 60)
        if now < sahur { return .ambient }
        if now < imsak { return .sahur(progress: fraction(from: sahur, to: imsak)) }
        if now < subuh { return .imsak(progress: fraction(from: imsak, to: subuh)) }
        if now < nearIftar { return .ambient }
        if now < maghrib { return .beforeIftar(progress: fraction(from: nearIftar, to: maghrib)) }
        return now.timeIntervalSince(maghrib) < MenuBarState.activeWindow ? .iftar : .ambient
    }

    private func fraction(from start: Date, to end: Date) -> Double {
        let length = end.timeIntervalSince(start)
        guard length > 0 else { return 0 }
        return min(max(now.timeIntervalSince(start) / length, 0), 1)
    }

    private func countdown(to time: PrayerTime) -> String? {
        guard state?.next != time else { return nil }
        let title = countdownTitle(for: time)
        let remaining = Fmt.hoursMinutes(time.date.timeIntervalSince(now))
        return String(localized: "\(title) in \(remaining)")
    }
}
