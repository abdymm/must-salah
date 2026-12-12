import StoreKit
import SwiftUI

/// Settings inside the panel, split into tabs.
struct SettingsView: View {
    /// The same for every tab: the menu bar panel doesn't grow when a taller tab is selected.
    /// Fits the longest tab (Prayers); anything taller scrolls.
    private static let tabHeight: CGFloat = 390

    @Environment(PrayerStore.self) private var store
    @State private var tab = SettingsTab.general

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Button {
                    store.showingSettings = false
                } label: {
                    Image(systemName: "chevron.backward") // flips automatically in Arabic
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                Text("Settings").font(.headline)
            }

            HStack(spacing: 4) {
                ForEach(SettingsTab.allCases) { item in
                    tabButton(item)
                }
            }

            ScrollView {
                Group {
                    switch tab {
                    case .general: GeneralSettings()
                    case .prayers: PrayerSettings()
                    case .pause: PauseSettings()
                    case .ramadan: RamadanSettings()
                    #if DEBUG
                    case .debug: DebugSettings()
                    #endif
                    }
                }
                .frame(maxWidth: .infinity, alignment: .top)
            }
            .id(tab) // start each tab at the top
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: Self.tabHeight)
        }
    }

    private func tabButton(_ item: SettingsTab) -> some View {
        let isSelected = item == tab
        return Button {
            tab = item
        } label: {
            VStack(spacing: 3) {
                Image(systemName: item.icon)
                    .font(.system(size: 15))
                    .frame(height: 18)
                item.label
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
            .background(RoundedRectangle(cornerRadius: 8).fill(isSelected ? Color.accentColor.opacity(0.15) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private enum SettingsTab: CaseIterable, Identifiable {
    case general, prayers, pause, ramadan
    #if DEBUG
    case debug
    #endif

    var id: Self { self }

    var label: Text {
        switch self {
        case .general: return Text("General")
        case .prayers: return Text("Prayers")
        case .pause: return Text("Khusyuk")
        case .ramadan: return Text("Ramadan")
        #if DEBUG
        case .debug: return Text(verbatim: "Debug")
        #endif
        }
    }

    var icon: String {
        switch self {
        case .general: return "gearshape"
        case .prayers: return "bell"
        case .pause: return "macwindow"
        case .ramadan: return "moon.stars"
        #if DEBUG
        case .debug: return "flask"
        #endif
        }
    }
}

// MARK: - Building blocks

/// A rounded group of rows, with an optional explanation below it.
private struct SettingsCard<Content: View>: View {
    var footer: LocalizedStringKey?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(spacing: 0) { content }
                .frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.06)))
            if let footer {
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
            }
        }
    }
}

/// A title on one side, its control on the other.
private struct SettingsRow<Control: View>: View {
    let title: Text
    @ViewBuilder let control: Control

    var body: some View {
        HStack(spacing: 8) {
            title.lineLimit(1)
            Spacer(minLength: 8)
            control
        }
        .settingsRowStyle()
    }
}

private struct RowDivider: View {
    var body: some View {
        Divider().padding(.leading, 12)
    }
}

private extension View {
    func settingsRowStyle() -> some View {
        frame(maxWidth: .infinity, minHeight: 28)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
    }

    /// The small switch used on every row. The row shows the title itself.
    func settingsSwitch() -> some View {
        labelsHidden().toggleStyle(.switch).controlSize(.mini)
    }
}

// MARK: - General

private struct GeneralSettings: View {
    @Environment(PrayerStore.self) private var store
    @State private var cityQuery = ""

    var body: some View {
        @Bindable var settings = store.settings

        VStack(spacing: 14) {
            SettingsCard {
                SettingsRow(title: Text("Location")) {
                    Picker("Location", selection: $settings.locationMode) {
                        Text("Automatic").tag(LocationMode.automatic)
                        Text("Manual").tag(LocationMode.manual)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    .onChange(of: settings.locationMode) {
                        if settings.locationMode == .automatic { store.refreshLocation() }
                    }
                }
                RowDivider()
                HStack(spacing: 6) {
                    Image(systemName: "location.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(settings.cityName).lineLimit(1)
                        if let status = store.locationStatus {
                            Text(status).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 8)
                    if settings.locationMode == .automatic {
                        Button("Update") { store.refreshLocation() }
                            .controlSize(.small)
                    }
                }
                .settingsRowStyle()
                if settings.locationMode == .manual {
                    RowDivider()
                    HStack {
                        TextField("City, e.g. Bandung", text: $cityQuery)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit(searchCity)
                        Button("Set", action: searchCity)
                            .disabled(cityQuery.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    .settingsRowStyle()
                }
            }

            SettingsCard(footer: "Changing the language restarts the app.") {
                SettingsRow(title: Text("Language")) {
                    Picker("Language", selection: Binding(
                        get: { store.settings.language },
                        set: { store.setLanguage($0) }
                    )) {
                        Text("System").tag(AppLanguage.system)
                        Text(verbatim: "English").tag(AppLanguage.en)
                        Text(verbatim: "Bahasa Indonesia").tag(AppLanguage.id)
                        Text(verbatim: "العربية").tag(AppLanguage.ar)
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }

            SettingsCard {
                SettingsRow(title: Text("Launch at login")) {
                    Toggle("Launch at login", isOn: Binding(
                        get: { store.launchAtLogin },
                        set: { store.setLaunchAtLogin($0) }
                    ))
                    .settingsSwitch()
                }
            }
        }
    }

    private func searchCity() {
        let query = cityQuery
        Task { await store.setManualCity(query) }
    }
}

// MARK: - Prayers

private struct PrayerSettings: View {
    @Environment(PrayerStore.self) private var store

    private static let adjustWidth: CGFloat = 110
    private static let alertWidth: CGFloat = 44

    var body: some View {
        @Bindable var settings = store.settings

        VStack(spacing: 14) {
            SettingsCard(footer: "Adjust shifts a time by whole minutes, e.g. to match your mosque. Alerts come 10 min before and at the time.") {
                HStack(spacing: 8) {
                    Spacer()
                    Text("Adjust").frame(width: Self.adjustWidth, alignment: .trailing)
                    Text("Alert").frame(width: Self.alertWidth, alignment: .trailing)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.top, 8)

                ForEach(PrayerName.alertable) { name in
                    prayerRow(name)
                    if name != PrayerName.alertable.last { RowDivider() }
                }
            }

            SettingsCard {
                SettingsRow(title: Text("Play adhan at prayer time")) {
                    Toggle("Play adhan at prayer time", isOn: $settings.adhanEnabled)
                        .settingsSwitch()
                        .onChange(of: settings.adhanEnabled) { store.rescheduleNotifications() }
                        .disabled(settings.adhanURL == nil)
                }
                RowDivider()
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Group {
                            if let fileName = settings.adhanFileName {
                                Text(verbatim: fileName)
                            } else {
                                Text("No file chosen")
                            }
                        }
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(.secondary)
                        if let status = store.adhanStatus {
                            Text(status).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 8)
                    Button("Choose…") { store.chooseAdhanFile() }
                    Button {
                        store.isAdhanPlaying ? store.stopAdhan() : store.testAdhan()
                    } label: {
                        Text(store.isAdhanPlaying ? LocalizedStringKey("Stop") : LocalizedStringKey("Test"))
                    }
                    .disabled(settings.adhanURL == nil)
                }
                .controlSize(.small)
                .settingsRowStyle()
            }
        }
    }

    private func prayerRow(_ name: PrayerName) -> some View {
        HStack(spacing: 8) {
            Image(systemName: name.icon)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.secondary)
                .frame(width: 20)
            Text(name.title)
            Spacer(minLength: 8)
            Group {
                if name == .imsak {
                    Text("Subuh − 10 min")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 4) {
                        Text(offsetLabel(for: name))
                            .monospacedDigit()
                            .foregroundStyle(store.settings.offsets[name, default: 0] == 0 ? Color.secondary : Color.primary)
                        Stepper("Adjust \(name.title)", value: offsetBinding(for: name), in: -15...15)
                            .labelsHidden()
                            .controlSize(.small)
                    }
                }
            }
            .frame(width: Self.adjustWidth, alignment: .trailing)
            Toggle("Alert for \(name.title)", isOn: notifyBinding(for: name))
                .settingsSwitch()
                .frame(width: Self.alertWidth, alignment: .trailing)
        }
        .settingsRowStyle()
    }

    private func offsetLabel(for name: PrayerName) -> String {
        let minutes = store.settings.offsets[name, default: 0]
        let value = String(abs(minutes))
        if minutes == 0 { return String(localized: "0 min") }
        return minutes > 0 ? String(localized: "+\(value) min") : String(localized: "−\(value) min")
    }

    private func offsetBinding(for name: PrayerName) -> Binding<Int> {
        Binding(
            get: { store.settings.offsets[name, default: 0] },
            set: { minutes in
                store.settings.offsets[name] = minutes == 0 ? nil : minutes
                store.recalculate()
            }
        )
    }

    private func notifyBinding(for name: PrayerName) -> Binding<Bool> {
        Binding(
            get: { store.settings.notifyPrayers.contains(name) },
            set: { isOn in
                if isOn {
                    store.settings.notifyPrayers.insert(name)
                } else {
                    store.settings.notifyPrayers.remove(name)
                }
                store.rescheduleNotifications()
            }
        )
    }
}

// MARK: - Pause

private struct PauseSettings: View {
    @Environment(PrayerStore.self) private var store

    var body: some View {
        @Bindable var settings = store.settings

        VStack(spacing: 14) {
            SettingsCard(footer: "At prayer time, covers every screen with the sky and a verse or hadith. You can skip it 10 seconds before it starts, or hold Esc for 3 seconds to close it.") {
                SettingsRow(title: Text("Khusyuk mode")) {
                    Toggle("Khusyuk mode", isOn: $settings.pauseEnabled)
                        .settingsSwitch()
                }
                if settings.pauseEnabled {
                    RowDivider()
                    SettingsRow(title: Text("Length")) {
                        Picker("Length", selection: $settings.pauseMinutes) {
                            ForEach(AppSettings.pauseLengths, id: \.self) { minutes in
                                Text("\(String(minutes)) min").tag(minutes)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize()
                    }
                    ForEach(PrayerName.prayers) { name in
                        RowDivider()
                        SettingsRow(title: Text(name.title)) {
                            Toggle(name.title, isOn: pauseBinding(for: name))
                                .settingsSwitch()
                        }
                    }
                }
            }

            Button {
                store.previewPause()
            } label: {
                Label("Preview", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .controlSize(.large)
        }
    }

    private func pauseBinding(for name: PrayerName) -> Binding<Bool> {
        Binding(
            get: { store.settings.pausePrayers.contains(name) },
            set: { isOn in
                if isOn {
                    store.settings.pausePrayers.insert(name)
                } else {
                    store.settings.pausePrayers.remove(name)
                }
            }
        )
    }
}

// MARK: - Ramadan

private struct RamadanSettings: View {
    @Environment(PrayerStore.self) private var store

    var body: some View {
        @Bindable var settings = store.settings

        VStack(spacing: 14) {
            SettingsCard(footer: "On fasting days, counts down to Imsak and iftar. Change the Hijri date if it differs from your local announcement.") {
                SettingsRow(title: Text("Ramadan mode")) {
                    Picker("Ramadan mode", selection: $settings.ramadanMode) {
                        Text("Automatic").tag(RamadanMode.automatic)
                        Text("On").tag(RamadanMode.on)
                        Text("Off").tag(RamadanMode.off)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    .onChange(of: settings.ramadanMode) { store.recalculate() }
                }
                RowDivider()
                SettingsRow(title: Text("Hijri date")) {
                    Text(Fmt.hijri(HijriDate.adjusted(store.now, by: settings.hijriAdjustment)))
                        .monospacedDigit()
                        .foregroundStyle(settings.hijriAdjustment == 0 ? Color.secondary : Color.primary)
                    Stepper("Hijri date", value: $settings.hijriAdjustment, in: -1...1)
                        .labelsHidden()
                        .controlSize(.small)
                        .onChange(of: settings.hijriAdjustment) { store.recalculate() }
                }
            }

            SettingsCard(footer: "On fasting days: 45 min before Imsak, then 10 min before and at Imsak.") {
                SettingsRow(title: Text("Sahur and Imsak reminders")) {
                    Toggle("Sahur and Imsak reminders", isOn: $settings.sahurReminders)
                        .settingsSwitch()
                        .onChange(of: settings.sahurReminders) { store.rescheduleNotifications() }
                }
            }
            .disabled(settings.ramadanMode == .off)
        }
    }
}

// MARK: - Debug

#if DEBUG
private struct DebugSettings: View {
    @Environment(PrayerStore.self) private var store
    @Environment(\.requestReview) private var requestReview
    @AppStorage("debugSkySimulator") private var showsSkySimulator = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Time simulator (debug)").font(.headline)
            DatePicker(
                "Time",
                selection: Binding(get: { store.now }, set: { store.simulate($0) }),
                displayedComponents: [.date, .hourAndMinute]
            )
            .datePickerStyle(.stepperField)

            HStack {
                Button("Next prayer −10m 5s") { store.simulateBeforeNextPrayer(seconds: 605) }
                    .help("Countdown mode starts 5 seconds later")
                Button("Next prayer −5s") { store.simulateBeforeNextPrayer(seconds: 5) }
                    .help("Prayer starts 5 seconds later: active state, notification, adhan")
                Spacer()
                Button("Reset") { store.resetSimulation() }
                    .disabled(!store.isSimulating)
            }

            Text("Shifts the app's clock; it keeps ticking from there. Not saved, resets on relaunch.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider()

            Toggle(isOn: $showsSkySimulator) {
                Text(verbatim: "Show sky controls in the panel")
            }
            Button {
                requestReview()
            } label: {
                Text(verbatim: "Test rating prompt")
            }
        }
    }
}
#endif
