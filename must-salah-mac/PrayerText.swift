import Foundation

/// A verse or hadith for the full-screen pause, from PrayerTexts.json.
///
/// The texts are copied unchanged from QuranEnc.com and HadeethEnc.com. Their terms require that:
/// no edits, and the source and version stay visible. Update the version in `credits` with the text.
struct PrayerText: Decodable {
    struct Translation: Decodable {
        let text: String
        /// The translators' footnotes, for texts with markers like "[91]".
        let note: String?
    }

    let id: String
    /// `PrayerScene` raw values, "any" (every prayer except Jumat) or "ramadan".
    let scenes: [String]
    let arabic: String
    /// By language code. There's none for Arabic.
    let translations: [String: Translation]
    let references: [String: String]
    let credits: [String: String]

    private static let language = Bundle.main.preferredLocalizations.first ?? "en"

    /// Nil when the app runs in Arabic.
    var translation: Translation? {
        Self.language == "ar" ? nil : translations[Self.language] ?? translations["en"]
    }
    var reference: String { references[Self.language] ?? references["en"] ?? "" }
    var credit: String { credits[Self.language] ?? credits["en"] ?? "" }

    private static let all: [PrayerText] = {
        guard let url = Bundle.main.url(forResource: "PrayerTexts", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let texts = try? JSONDecoder().decode([PrayerText].self, from: data)
        else {
            assertionFailure("PrayerTexts.json is missing or invalid")
            return []
        }
        return texts
    }()

    /// A different text each day, from those that fit the prayer.
    static func pick(for scene: PrayerScene, isRamadan: Bool, on date: Date) -> PrayerText? {
        var wanted: Set<String> = [scene.rawValue]
        if scene != .jumat { wanted.insert("any") }
        if isRamadan { wanted.insert("ramadan") }

        let fitting = all.filter { !wanted.isDisjoint(with: $0.scenes) }
        guard !fitting.isEmpty else { return nil }
        let day = Calendar.current.ordinality(of: .day, in: .era, for: date) ?? 0
        return fitting[day % fitting.count]
    }
}
