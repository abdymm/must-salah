import AppKit
import CoreText
import Foundation
import Observation
import SwiftUI

/// What one full-screen pause shows.
struct PauseSession {
    let prayer: PrayerTime
    let scene: PrayerScene
    let ramadan: RamadanScene?
    let moment: SkyMoment
    let text: PrayerText?
    /// Real time, not the store's simulated clock.
    let startedAt: Date
    let endsAt: Date
}

// MARK: - Store

extension PrayerStore {
    /// Called on every tick. The pause never starts without its notice first, so waking the Mac
    /// in the middle of a prayer time doesn't cover the screen by surprise.
    func updatePause() {
        if let announced = pause.announced {
            let elapsed = now.timeIntervalSince(announced.date)
            if !settings.pauseEnabled || elapsed >= 60 {
                pause.dismissNotice()
            } else if elapsed >= 0 {
                startPause(for: announced, lasting: TimeInterval(settings.pauseMinutes * 60))
            }
            return
        }

        guard settings.pauseEnabled,
              case .approaching(let next)? = state,
              settings.pausePrayers.contains(next.name),
              next.date.timeIntervalSince(now) <= PauseController.noticeLead,
              pause.lastAnnounced != next.date
        else { return }
        pause.announce(next, startsAt: next.date.addingTimeInterval(-timeOffset))
    }

    /// Shows the next prayer's pause for 30 seconds. Does nothing while a notice is up: the real one is seconds away.
    func previewPause() {
        guard pause.announced == nil,
              let next = (today + tomorrow).first(where: { $0.name.isPrayer && $0.date > now })
        else { return }
        startPause(for: next, lasting: 30)
    }

    private func startPause(for prayer: PrayerTime, lasting duration: TimeInterval) {
        guard let scene = PrayerScene(prayer: prayer) else {
            pause.dismissNotice()
            return
        }
        var ramadan: RamadanScene?
        if isFasting(on: prayer.date) {
            ramadan = prayer.name == .maghrib ? .iftar : .ambient
        }
        let isRamadan = settings.ramadanMode != .off
            && HijriDate.ramadanDay(on: prayer.date, adjustment: settings.hijriAdjustment) != nil
        let started = Date()

        pause.start(PauseSession(
            prayer: prayer,
            scene: scene,
            ramadan: ramadan,
            // A minute in, so the sky has already moved on to this prayer.
            moment: SkyMoment(
                now: prayer.date.addingTimeInterval(60),
                today: today.contains(prayer) ? today : tomorrow,
                tomorrow: tomorrow
            ),
            text: PrayerText.pick(for: scene, isRamadan: isRamadan, on: prayer.date),
            startedAt: started,
            endsAt: started.addingTimeInterval(duration)
        ))
    }
}

// MARK: - Controller

/// Owns the notice and the windows that cover every screen.
/// It's a reminder, not a lock: holding Esc or the button always closes it.
@Observable
final class PauseController {
    /// How long before the prayer the notice with the Skip button appears.
    static let noticeLead: TimeInterval = 10
    static let holdDuration: TimeInterval = 3

    /// Esc or the on-screen button is being held down.
    private(set) var isHolding = false

    /// The prayer whose notice is showing.
    @ObservationIgnored private(set) var announced: PrayerTime?
    /// Announced already, so a skipped pause doesn't come back.
    @ObservationIgnored private(set) var lastAnnounced: Date?
    /// The user closed the pause early.
    @ObservationIgnored var onSkip: (() -> Void)?

    @ObservationIgnored private var session: PauseSession?
    @ObservationIgnored private var windows: [NSPanel] = []
    @ObservationIgnored private var notice: NSPanel?
    @ObservationIgnored private var endTask: Task<Void, Never>?
    @ObservationIgnored private var holdTask: Task<Void, Never>?
    @ObservationIgnored private var isEscapeDown = false
    /// Closed, but still catching Esc until it's released.
    @ObservationIgnored private var isWaitingForRelease = false
    @ObservationIgnored private var releaseTask: Task<Void, Never>?
    @ObservationIgnored private var keyMonitor: Any?
    @ObservationIgnored private var screenObserver: NSObjectProtocol?

    // MARK: Notice

    func announce(_ prayer: PrayerTime, startsAt: Date) {
        close() // a preview would hide the notice
        announced = prayer
        lastAnnounced = prayer.date

        let view = PauseNoticeView(prayer: prayer, startsAt: startsAt) { [weak self] in self?.dismissNotice() }
        let hosting = ClickThroughHostingView(rootView: view)
        let size = hosting.fittingSize
        let area = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? .zero
        let panel = makePanel(
            frame: CGRect(x: area.midX - size.width / 2, y: area.maxY - size.height - 12, width: size.width, height: size.height),
            level: .statusBar
        )
        panel.hasShadow = true
        panel.contentView = hosting
        panel.orderFrontRegardless()
        notice = panel
    }

    func dismissNotice() {
        announced = nil
        notice?.close()
        notice = nil
    }

    // MARK: Pause

    func start(_ session: PauseSession) {
        dismissNotice()
        finish()
        self.session = session
        showWindows(for: session)

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            guard let self else { return event }
            return self.handle(event)
        }
        // A display was connected or removed: cover the new set of screens.
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.coverScreensAgain() }
        }
        let duration = session.endsAt.timeIntervalSince(session.startedAt)
        endTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            self?.close()
        }
    }

    /// Closes everything and forgets the last notice, e.g. when the simulated time changes.
    func reset() {
        dismissNotice()
        finish()
        lastAnnounced = nil
    }

    /// Closes the pause. While Esc is still down, the windows only turn invisible and keep catching it.
    /// Otherwise the key's repeats would reach the app underneath and could close a dialog there.
    private func close() {
        guard isEscapeDown, session != nil else {
            finish()
            return
        }
        guard !isWaitingForRelease else { return }
        isWaitingForRelease = true
        endTask?.cancel()
        endHold()
        for window in windows {
            window.alphaValue = 0
            window.ignoresMouseEvents = true
        }
        finishUnlessEscapeRepeats()
    }

    /// In case the key's release is never reported. Even the slowest key repeat is quicker than this.
    private func finishUnlessEscapeRepeats() {
        releaseTask?.cancel()
        releaseTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            self?.finish()
        }
    }

    private func finish() {
        endTask?.cancel()
        endTask = nil
        releaseTask?.cancel()
        releaseTask = nil
        isWaitingForRelease = false
        isEscapeDown = false
        endHold()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
        session = nil
        closeWindows()
    }

    func skip() {
        close()
        onSkip?()
    }

    // MARK: Holding to close

    func beginHold() {
        guard session != nil, !isWaitingForRelease, holdTask == nil else { return }
        isHolding = true
        holdTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.holdDuration))
            guard !Task.isCancelled else { return }
            self?.skip()
        }
    }

    func endHold() {
        holdTask?.cancel()
        holdTask = nil
        isHolding = false
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        let escape: UInt16 = 53
        if event.keyCode == escape {
            if event.type == .keyUp {
                isEscapeDown = false
                endHold()
                if isWaitingForRelease { finish() }
            } else {
                isEscapeDown = true
                if isWaitingForRelease {
                    finishUnlessEscapeRepeats()
                } else if !event.isARepeat {
                    beginHold()
                }
            }
            return nil
        }
        // Swallow other typing (it would only beep), but leave shortcuts like ⌘Tab alone.
        return event.modifierFlags.contains(.command) ? event : nil
    }

    // MARK: Windows

    private func showWindows(for session: PauseSession, fadesIn: Bool = true) {
        let mainScreen = NSScreen.main
        for screen in NSScreen.screens {
            let panel = makePanel(frame: screen.frame, level: .screenSaver)
            let hosting = ClickThroughHostingView(rootView: PauseView(session: session, controller: self, fadesIn: fadesIn))
            hosting.sizingOptions = [] // the screen decides the size, not the content
            panel.contentView = hosting
            panel.setFrame(screen.frame, display: true)
            panel.orderFrontRegardless()
            windows.append(panel)
            if screen == mainScreen { panel.makeKey() }
        }
        if !windows.contains(where: \.isKeyWindow) { windows.first?.makeKey() }
    }

    private func closeWindows() {
        windows.forEach { $0.close() }
        windows = []
    }

    private func coverScreensAgain() {
        guard let session, !isWaitingForRelease,
              windows.map(\.frame) != NSScreen.screens.map(\.frame)
        else { return }
        closeWindows()
        showWindows(for: session, fadesIn: false)
    }

    private func makePanel(frame: CGRect, level: NSWindow.Level) -> NSPanel {
        let panel = KeyablePanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = level
        // Every Space, including other apps' full-screen ones.
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        return panel
    }
}

/// Borderless windows can't receive Esc unless they say they can become key.
private final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }

    /// Without this, macOS may push the window below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Reacts to the first click, even when another app or screen has the focus.
private final class ClickThroughHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// MARK: - Views

private struct PauseNoticeView: View {
    let prayer: PrayerTime
    let startsAt: Date
    let skip: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: prayer.name.icon)
                .font(.title2)
                .foregroundStyle(.orange)
            TimelineView(.periodic(from: startsAt.addingTimeInterval(-PauseController.noticeLead), by: 1)) { timeline in
                let seconds = String(max(0, Int(startsAt.timeIntervalSince(timeline.date).rounded())))
                Text("\(prayer.title) pause starts in \(seconds) s")
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Skip", action: skip)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(width: 360)
        .background(RoundedRectangle(cornerRadius: 12).fill(.regularMaterial))
    }
}

private struct PauseView: View {
    let session: PauseSession
    let controller: PauseController
    let fadesIn: Bool
    @State private var isVisible = false

    var body: some View {
        ZStack {
            SkyScene(
                moment: session.moment,
                openedAt: session.startedAt,
                prayer: session.scene,
                ramadan: session.ramadan,
                isFullScreen: true
            )
            .ignoresSafeArea()

            // The largest text that fits, so it's never cut off on a small screen.
            ViewThatFits(in: .vertical) {
                content(textScale: 1)
                content(textScale: 0.8)
                content(textScale: 0.6)
            }
            .frame(maxWidth: 760)
            .padding(.horizontal, 40)
            .padding(.vertical, 100)

            controls
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 26)
        }
        .foregroundStyle(.white)
        .opacity(isVisible || !fadesIn ? 1 : 0)
        .onAppear {
            withAnimation(.easeIn(duration: 0.8)) { isVisible = true }
        }
    }

    private func content(textScale: CGFloat) -> some View {
        VStack(spacing: 44) {
            title
                .font(.system(size: 17, weight: .medium))
                .monospacedDigit()
                .opacity(0.8)
            if let text = session.text { PrayerTextView(text: text, scale: textScale) }
        }
    }

    /// "It's Subuh time · 04:21"
    private var title: some View {
        HStack(spacing: 8) {
            if session.ramadan == .iftar {
                Text("Time to break your fast")
            } else {
                Text("It's \(session.prayer.title) time")
            }
            Text(verbatim: "·")
            Text(verbatim: Fmt.time(session.prayer.date))
        }
    }

    /// Small and quiet on the dark ground at the bottom. Holding the text works like holding Esc.
    private var controls: some View {
        VStack(spacing: 7) {
            HStack(spacing: 8) {
                TimelineView(.periodic(from: session.startedAt, by: 1)) { timeline in
                    Text(verbatim: Fmt.minutesSeconds(session.endsAt.timeIntervalSince(timeline.date)))
                        .monospacedDigit()
                }
                Text(verbatim: "·")
                Text("Hold Esc to close")
            }
            .font(.system(size: 13))
            .opacity(0.65)
            // Fills up while holding.
            Capsule()
                .fill(.white)
                .frame(width: 140, height: 2)
                .scaleEffect(x: controller.isHolding ? 1 : 0)
        }
        .animation(.linear(duration: controller.isHolding ? PauseController.holdDuration : 0.2), value: controller.isHolding)
        .padding(.horizontal, 24)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in controller.beginHold() }
                .onEnded { _ in controller.endHold() }
        )
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { controller.skip() }
    }
}

private struct PrayerTextView: View {
    let text: PrayerText
    let scale: CGFloat

    /// Scheherazade New places every Quranic mark correctly, which the macOS fonts don't all do.
    /// It's registered for this app only, the first time it's needed.
    private static let arabicFont: String = {
        guard let url = Bundle.main.url(forResource: "ScheherazadeNew-Regular", withExtension: "ttf"),
              CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        else { return "Times New Roman" }
        return "ScheherazadeNew-Regular"
    }()

    var body: some View {
        VStack(spacing: 24) {
            Text(verbatim: text.arabic)
                .font(.custom(Self.arabicFont, fixedSize: 46 * scale))
                .lineSpacing(2 * scale)
                .environment(\.layoutDirection, .rightToLeft)
            if let translation = text.translation {
                Text(verbatim: translation.text)
                    .font(.system(size: 18 * scale))
                    .lineSpacing(5 * scale)
                    .opacity(0.85)
                    .frame(maxWidth: 620)
                if let note = translation.note {
                    Text(verbatim: note)
                        .font(.system(size: 12))
                        .opacity(0.55)
                }
            }
            VStack(spacing: 4) {
                Text(verbatim: text.reference).font(.system(size: 13, weight: .medium)).opacity(0.75)
                Text(verbatim: text.credit).font(.system(size: 10)).opacity(0.5)
            }
        }
        .multilineTextAlignment(.center)
    }
}
