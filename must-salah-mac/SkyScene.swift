import Foundation
import SwiftUI

/// Which sky to show, and how far through that part of the day we are.
struct SkyMoment: Equatable {
    enum Phase {
        case night   // Isya → Subuh
        case dawn    // Subuh → Syuruk
        case day     // Syuruk → Ashar
        case golden  // Ashar → Maghrib
        case sunset  // Maghrib → Isya
    }

    let phase: Phase
    /// 0 at the start of the phase, 1 at its end.
    let progress: Double
    /// The sun's way across the sky: 0 at Syuruk, 1 at Maghrib.
    let sunProgress: Double

    init(now: Date, today: [PrayerTime], tomorrow: [PrayerTime]) {
        func date(_ name: PrayerName, in times: [PrayerTime]) -> Date? {
            times.first { $0.name == name }?.date
        }
        func fraction(from start: Date, to end: Date) -> Double {
            let length = end.timeIntervalSince(start)
            guard length > 0 else { return 0 }
            return min(max(now.timeIntervalSince(start) / length, 0), 1)
        }

        guard let subuh = date(.subuh, in: today),
              let syuruk = date(.syuruk, in: today),
              let ashar = date(.ashar, in: today),
              let maghrib = date(.maghrib, in: today),
              let isya = date(.isya, in: today)
        else {
            // No times could be calculated (e.g. near the poles).
            phase = .day
            progress = 0.5
            sunProgress = 0.5
            return
        }

        let oneDay: TimeInterval = 24 * 60 * 60
        sunProgress = fraction(from: syuruk, to: maghrib)

        if now < subuh {
            phase = .night
            progress = fraction(from: isya.addingTimeInterval(-oneDay), to: subuh)
        } else if now < syuruk {
            phase = .dawn
            progress = fraction(from: subuh, to: syuruk)
        } else if now < ashar {
            phase = .day
            progress = fraction(from: syuruk, to: ashar)
        } else if now < maghrib {
            phase = .golden
            progress = fraction(from: ashar, to: maghrib)
        } else if now < isya {
            phase = .sunset
            progress = fraction(from: maghrib, to: isya)
        } else {
            let nextSubuh = date(.subuh, in: tomorrow) ?? subuh.addingTimeInterval(oneDay)
            phase = .night
            progress = fraction(from: isya, to: nextSubuh)
        }
    }
}

/// The calm animation shown for 30 minutes after a prayer starts, on top of the mosque's glow.
enum PrayerScene: String {
    case subuh    // first light spreads along the horizon, mist drifts past the mosque
    case dzuhur   // sun rays turn slowly
    case jumat    // Dzuhur's rays, plus rings spreading from the minarets
    case ashar    // a few birds glide across
    case maghrib  // lanterns light up one by one
    case isya     // one shooting star, then brighter stars

    init?(prayer: PrayerTime) {
        switch prayer.name {
        case .subuh: self = .subuh
        case .dzuhur: self = prayer.isJumat ? .jumat : .dzuhur
        case .ashar: self = .ashar
        case .maghrib: self = .maghrib
        case .isya: self = .isya
        case .imsak, .syuruk: return nil
        }
    }
}

/// Animated sky behind the panel's header. The sun or moon glides into place when the panel
/// opens, then clouds drift and stars twinkle until it closes. Still with Reduce Motion on.
struct SkyScene: View {
    static let height: CGFloat = 130
    private static let introDuration: TimeInterval = 1.4
    /// A full screen's width in the painter's units.
    private static let fullScreenWidth: CGFloat = 620

    let moment: SkyMoment
    /// When the panel opened, in real time (not the store's simulated clock). Nil while closed.
    let openedAt: Date?
    /// Set for 30 minutes after a prayer starts: the mosque glows and the prayer's own animation plays.
    let prayer: PrayerScene?
    /// Hangs lanterns above the mosque and adds a small village.
    let ramadan: RamadanScene?
    /// Covers a whole screen: everything is drawn larger, and the whole sky is dimmed for centred text.
    var isFullScreen = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion || openedAt == nil)) { timeline in
            let elapsed = secondsSinceOpened(at: timeline.date)
            let painter = SkyPainter(
                moment: moment,
                prayer: prayer,
                ramadan: ramadan,
                time: reduceMotion ? 0 : elapsed,
                intro: reduceMotion ? 1 : Self.easeOut(elapsed / Self.introDuration),
                isStill: reduceMotion,
                isFullScreen: isFullScreen
            )
            Canvas { context, size in
                // Painted in the panel's small units, then scaled up.
                let scale = isFullScreen ? max(size.width / Self.fullScreenWidth, 1) : 1
                context.scaleBy(x: scale, y: scale)
                painter.draw(in: &context, size: CGSize(width: size.width / scale, height: size.height / scale))
            }
        }
        // Painted left to right, then mirrored as a whole for Arabic, so the text stays on the clear side.
        .environment(\.layoutDirection, .leftToRight)
        .scaleEffect(x: layoutDirection == .rightToLeft ? -1 : 1, y: 1)
        .accessibilityHidden(true)
    }

    private func secondsSinceOpened(at date: Date) -> TimeInterval {
        guard let openedAt else { return 0 }
        return max(date.timeIntervalSince(openedAt), 0)
    }

    private static func easeOut(_ value: Double) -> Double {
        let remaining = 1 - min(max(value, 0), 1)
        return 1 - remaining * remaining * remaining
    }
}

// MARK: - Palette

private struct SkyPalette {
    let sky: [Color]
    let ground: Color
    let disc: Color
    let glow: Color
    let cloud: Color
    let cloudOpacity: Double
    /// Opacity of the mosque's lit windows.
    let lights: Double

    static func palette(for phase: SkyMoment.Phase) -> SkyPalette {
        switch phase {
        case .night:
            SkyPalette(
                sky: [Color(hex: 0x0B1030), Color(hex: 0x1B2150), Color(hex: 0x3A3A74)],
                ground: Color(hex: 0x070A1A), disc: Color(hex: 0xF6F0D8), glow: Color(hex: 0xAEB8FF),
                cloud: Color(hex: 0x8A90C8), cloudOpacity: 0.12, lights: 0.95
            )
        case .dawn:
            SkyPalette(
                sky: [Color(hex: 0x1A2350), Color(hex: 0x5A4B86), Color(hex: 0xEE9C78)],
                ground: Color(hex: 0x17142E), disc: Color(hex: 0xFFD9A0), glow: Color(hex: 0xFFB27A),
                cloud: Color(hex: 0xF3B7A6), cloudOpacity: 0.35, lights: 0.7
            )
        case .day:
            SkyPalette(
                sky: [Color(hex: 0x1C66AE), Color(hex: 0x4595D2), Color(hex: 0xA5D3EE)],
                ground: Color(hex: 0x143A4C), disc: Color(hex: 0xFFE27A), glow: Color(hex: 0xFFF3C0),
                cloud: .white, cloudOpacity: 0.85, lights: 0
            )
        case .golden:
            SkyPalette(
                sky: [Color(hex: 0x4F6A9E), Color(hex: 0xC98F66), Color(hex: 0xF7CB80)],
                ground: Color(hex: 0x33252C), disc: Color(hex: 0xFFD066), glow: Color(hex: 0xFFD890),
                cloud: Color(hex: 0xFFE9CC), cloudOpacity: 0.6, lights: 0
            )
        case .sunset:
            SkyPalette(
                sky: [Color(hex: 0x2B1E5C), Color(hex: 0xA8476F), Color(hex: 0xF99350)],
                ground: Color(hex: 0x1B1030), disc: Color(hex: 0xFFB45A), glow: Color(hex: 0xFF8F5A),
                cloud: Color(hex: 0xE88A8A), cloudOpacity: 0.4, lights: 0.85
            )
        }
    }
}

private extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

// MARK: - Painter

/// Draws one frame. Everything is a pure function of the moment, the time since opening, and the intro.
private struct SkyPainter {
    let moment: SkyMoment
    let prayer: PrayerScene?
    let ramadan: RamadanScene?
    /// Seconds since the panel opened.
    let time: Double
    /// 0 → 1 while the sun or moon glides into place.
    let intro: Double
    /// Reduce Motion: draw one settled frame.
    let isStill: Bool
    let isFullScreen: Bool

    private struct Star {
        let x: Double
        let y: Double
        let radius: Double
        let speed: Double
        let offset: Double
    }

    /// Scattered once with a fixed seed, so the stars stay in the same places.
    private static let stars: [Star] = {
        var seed: UInt64 = 20_261_109
        func next() -> Double {
            seed = (seed &* 1_103_515_245 &+ 12_345) % 2_147_483_648
            return Double(seed) / 2_147_483_648
        }
        return (0..<44).map { _ in
            Star(x: next(), y: next() * 0.68, radius: 0.5 + next() * 0.8, speed: 0.8 + next() * 1.8, offset: next() * 6.28)
        }
    }()

    private static let clouds: [(start: Double, y: Double, scale: Double, speed: Double)] = [
        (start: 70, y: 50, scale: 0.9, speed: 5),
        (start: 170, y: 66, scale: 0.65, speed: 3.5),
        (start: 250, y: 42, scale: 0.55, speed: 4.2),
    ]

    func draw(in context: inout GraphicsContext, size: CGSize) {
        let palette = SkyPalette.palette(for: moment.phase)
        let horizon = size.height - 30
        let mosqueX = size.width * 0.8

        context.fill(
            Path(CGRect(origin: .zero, size: size)),
            with: .linearGradient(
                Gradient(colors: palette.sky),
                startPoint: .zero,
                endPoint: CGPoint(x: 0, y: horizon)
            )
        )
        if prayer == .subuh {
            drawFirstLight(in: context, size: size, horizon: horizon)
        }
        if case .imsak(let progress)? = ramadan {
            drawDawnLine(in: context, size: size, horizon: horizon, progress: progress)
        }
        drawStars(in: &context, size: size)
        if prayer == .dzuhur || prayer == .jumat {
            drawRays(in: &context, size: size, horizon: horizon, palette: palette)
        }
        if moment.phase == .night {
            drawMoon(in: &context, size: size, palette: palette)
        } else {
            drawSun(in: &context, size: size, horizon: horizon, palette: palette)
        }
        if !isFullScreen { // clouds would pass behind the verse
            drawClouds(in: &context, size: size, palette: palette)
        }
        if ramadan == .iftar {
            drawSkyLanterns(in: &context, size: size, horizon: horizon)
        }
        if let ramadan {
            drawHangingLanterns(in: context, size: size, scene: ramadan, palette: palette)
        }
        if prayer == .isya {
            drawShootingStar(in: &context, size: size)
        }
        if prayer == .ashar {
            drawBirds(in: &context, size: size, palette: palette)
        }
        if prayer != nil {
            // Breathes slowly, once every 4 seconds or so.
            let breath = 0.5 + 0.5 * sin(time * 1.6)
            drawGlow(
                in: &context,
                at: CGPoint(x: mosqueX, y: horizon - 22),
                radius: 62 + 8 * breath,
                color: Color(hex: 0xFFE3A0),
                opacity: (0.55 + 0.25 * breath) * intro
            )
        }
        if prayer == .jumat {
            drawRings(in: &context, mosqueX: mosqueX, horizon: horizon)
        }
        drawMosque(in: &context, centerX: mosqueX, base: horizon + 4, palette: palette)
        if let ramadan {
            drawVillage(in: &context, size: size, horizon: horizon, scene: ramadan, palette: palette)
        } else if prayer == .maghrib {
            drawLanterns(in: &context, size: size, mosqueX: mosqueX, horizon: horizon, palette: palette)
        }
        if prayer == .subuh {
            drawMist(in: context, size: size, horizon: horizon)
        }
        drawGround(in: &context, size: size, horizon: horizon, palette: palette)
        drawTextShade(in: &context, size: size)
    }

    // MARK: Sky

    private func drawStars(in context: inout GraphicsContext, size: CGSize) {
        let strength: Double
        switch moment.phase {
        case .night: strength = 1
        case .dawn: strength = 1 - moment.progress
        case .sunset: strength = moment.progress * 0.8
        case .day, .golden: return
        }
        // At Isya the stars brighten once the shooting star has passed.
        let boost: Double = prayer == .isya ? 1 + 0.4 * stage(from: 3, lasting: 2.5) : 1
        for star in Self.stars {
            let twinkle = 0.6 + 0.4 * sin(time * star.speed + star.offset)
            let center = CGPoint(x: star.x * Double(size.width), y: star.y * Double(size.height))
            context.fill(
                circle(at: center, radius: star.radius * (0.6 + 0.4 * boost)),
                with: .color(.white.opacity(min(strength * twinkle * 0.9 * boost, 1)))
            )
        }
    }

    /// Rises at mid-panel, peaks to the right of the headline, and sets behind the mosque.
    private func sunPosition(_ progress: Double, size: CGSize, horizon: CGFloat) -> CGPoint {
        let x: Double = Double(size.width) * (0.46 + 0.34 * progress)
        let base: Double = Double(horizon) - 22 * progress
        let lift: Double = 45 * sin(Double.pi * progress)
        return CGPoint(x: x, y: base - lift)
    }

    private func drawSun(in context: inout GraphicsContext, size: CGSize, horizon: CGFloat, palette: SkyPalette) {
        var center: CGPoint
        var radius: Double = 12

        switch moment.phase {
        case .dawn:
            // Climbs from below the horizon until Syuruk.
            center = sunPosition(0, size: size, horizon: horizon)
            center.y += CGFloat(16 * (1 - moment.progress) + 24 * (1 - intro))
        case .sunset:
            // Sinks behind the mosque.
            center = sunPosition(1, size: size, horizon: horizon)
            center.y += CGFloat(34 * moment.progress - 30 * (1 - intro))
            radius = 22
        default:
            let progress = moment.sunProgress * intro
            center = sunPosition(progress, size: size, horizon: horizon)
            if progress > 0.5 {
                // Grows as it gets low in the afternoon.
                let low = 1 - sin(Double.pi * progress)
                radius += 10 * low * low
            }
        }

        let pulse = 1 + 0.04 * sin(time * 1.2)
        drawGlow(in: &context, at: center, radius: radius * 4.5 * pulse, color: palette.glow, opacity: 0.6)
        context.fill(circle(at: center, radius: radius), with: .color(palette.disc))
    }

    private func drawMoon(in context: inout GraphicsContext, size: CGSize, palette: SkyPalette) {
        let x: Double = Double(size.width) * (0.5 + 0.18 * moment.progress)
        let y: Double = 62 - 16 * sin(Double.pi * moment.progress) + 40 * (1 - intro)
        let center = CGPoint(x: x, y: y)
        let radius = 12.0

        drawGlow(in: &context, at: center, radius: radius * 3.6, color: palette.glow, opacity: 0.35 * intro)

        let moon = circle(at: center, radius: radius)
        let shadow = circle(at: CGPoint(x: x + 5.5, y: y - 3.5), radius: radius * 0.86)
        context.drawLayer { layer in
            layer.fill(moon, with: .color(palette.disc.opacity(intro)))
            layer.blendMode = .destinationOut
            layer.fill(shadow, with: .color(.black))
        }
    }

    private func drawGlow(in context: inout GraphicsContext, at center: CGPoint, radius: Double, color: Color, opacity: Double) {
        context.fill(
            circle(at: center, radius: radius),
            with: .radialGradient(
                Gradient(colors: [color.opacity(opacity), color.opacity(0)]),
                center: center,
                startRadius: 0,
                endRadius: radius
            )
        )
    }

    /// Clouds drift across the right side only, fading in past the headline so the text stays readable.
    private func drawClouds(in context: inout GraphicsContext, size: CGSize, palette: SkyPalette) {
        let left: Double = Double(size.width) * 0.42
        let span: Double = Double(size.width) - left + 60
        for cloud in Self.clouds {
            let travelled: Double = (cloud.start + time * cloud.speed).truncatingRemainder(dividingBy: span)
            let fadeIn = min(travelled / 50, 1)
            let shape = cloudPath(at: CGPoint(x: left + travelled, y: cloud.y), scale: CGFloat(cloud.scale))
            context.fill(shape, with: .color(palette.cloud.opacity(palette.cloudOpacity * fadeIn)))
        }
    }

    private func cloudPath(at center: CGPoint, scale: CGFloat) -> Path {
        var path = Path()
        path.addRoundedRect(
            in: CGRect(x: center.x - 24 * scale, y: center.y - 2 * scale, width: 48 * scale, height: 11 * scale),
            cornerSize: CGSize(width: 5.5 * scale, height: 5.5 * scale)
        )
        path.addEllipse(in: CGRect(x: center.x - 16 * scale, y: center.y - 10 * scale, width: 18 * scale, height: 18 * scale))
        path.addEllipse(in: CGRect(x: center.x - 4 * scale, y: center.y - 15 * scale, width: 23 * scale, height: 23 * scale))
        return path
    }

    // MARK: Ramadan

    private static let lanterns: [(x: Double, length: Double, speed: Double, offset: Double)] = [
        (x: 0.71, length: 28, speed: 0.9, offset: 0),
        (x: 0.795, length: 25, speed: 0.75, offset: 1.9),
        (x: 0.88, length: 29, speed: 0.85, offset: 3.1),
        (x: 0.96, length: 26, speed: 1, offset: 4.4),
    ]

    /// How brightly a hanging lantern burns, 0 → 1. Changes play out after the panel opens.
    private func lanternLevel(_ index: Int, in scene: RamadanScene) -> Double {
        switch scene {
        case .ambient, .sahur, .iftar:
            return 1
        case .imsak(let progress):
            let dimmed = 0.45 - 0.35 * progress
            return 1 - (1 - dimmed) * stage(from: 1 + Double(index) * 0.5, lasting: 4)
        case .beforeIftar(let progress):
            // One is lit at the start of the half hour, all four in the last few minutes.
            let lit = 1 + Int(progress * 3.99)
            return index < lit ? stage(from: 0.8 + Double(index) * 0.8, lasting: 0.9) : 0
        }
    }

    /// How brightly a village window is lit, 0 → 1.
    private func windowLevel(_ index: Int, of count: Int, in scene: RamadanScene, palette: SkyPalette) -> Double {
        switch scene {
        case .ambient:
            return index.isMultiple(of: 3) ? palette.lights * 0.7 : 0
        case .sahur(let progress):
            // More of the village is awake as Imsak gets closer.
            let awake = 3 + Int(progress * Double(count - 3) + 0.5)
            return index < awake ? stage(from: 0.8 + Double(index) * 0.5, lasting: 0.6) : 0
        case .imsak(let progress):
            let dimmed = 0.4 - 0.3 * progress
            return 1 - (1 - dimmed) * stage(from: 0.8 + Double(index) * 0.35, lasting: 2.5)
        case .beforeIftar:
            return 0
        case .iftar:
            return 1
        }
    }

    /// Lanterns on strings above the mosque, lowered in as the panel opens, then swaying gently.
    private func drawHangingLanterns(in context: GraphicsContext, size: CGSize, scene: RamadanScene, palette: SkyPalette) {
        // Less glow against a bright sky, more while everyone is breaking their fast.
        var glow = palette.lights > 0 ? 0.6 : 0.35
        if scene == .iftar { glow = 0.75 + 0.15 * sin(time * 1.4) }

        for (index, lantern) in Self.lanterns.enumerated() {
            let level = lanternLevel(index, in: scene)
            let length = CGFloat(lantern.length * (0.2 + 0.8 * intro))

            // Drawn straight down from the hook; the rotation does the swaying.
            var hanging = context
            hanging.translateBy(x: size.width * CGFloat(lantern.x), y: 0)
            hanging.rotate(by: .radians(0.07 * sin(time * lantern.speed + lantern.offset)))

            var string = Path()
            string.move(to: .zero)
            string.addLine(to: CGPoint(x: 0, y: length))
            hanging.stroke(string, with: .color(.white.opacity(0.4)), lineWidth: 0.7)

            hanging.translateBy(x: 0, y: length)
            hanging.scaleBy(x: 1.3, y: 1.3)
            drawGlow(in: &hanging, at: CGPoint(x: 0, y: 8), radius: 18, color: Color(hex: 0xFFD27A), opacity: glow * level * intro)
            hanging.fill(lanternShape(inset: 0), with: .color(Color(hex: 0xC98A2E)))
            hanging.fill(lanternShape(inset: 1.2), with: .color(Color(hex: 0x5E4224)))
            hanging.fill(lanternShape(inset: 1.2), with: .color(Color(hex: 0xFFE6A6).opacity(level)))
        }
    }

    /// A small pointed lantern, 14 points tall, hanging from the origin.
    private func lanternShape(inset: CGFloat) -> Path {
        var path = Path()
        if inset == 0 {
            path.move(to: CGPoint(x: -3, y: 4))
            path.addLine(to: .zero)
            path.addLine(to: CGPoint(x: 3, y: 4))
            path.closeSubpath()
        }
        path.move(to: CGPoint(x: -3 + inset, y: 4 + inset))
        path.addLine(to: CGPoint(x: 3 - inset, y: 4 + inset))
        path.addLine(to: CGPoint(x: 4.5 - inset, y: 9))
        path.addLine(to: CGPoint(x: 2.5 - inset * 0.6, y: 14 - inset))
        path.addLine(to: CGPoint(x: -2.5 + inset * 0.6, y: 14 - inset))
        path.addLine(to: CGPoint(x: -4.5 + inset, y: 9))
        path.closeSubpath()
        return path
    }

    /// Small houses on the horizon, left of the mosque.
    private func drawVillage(in context: inout GraphicsContext, size: CGSize, horizon: CGFloat, scene: RamadanScene, palette: SkyPalette) {
        let houses: [(x: Double, width: CGFloat, height: CGFloat, windows: Int)] = [
            (x: 0.40, width: 15, height: 9, windows: 1),
            (x: 0.452, width: 18, height: 12, windows: 2),
            (x: 0.51, width: 14, height: 8, windows: 1),
            (x: 0.56, width: 19, height: 13, windows: 2),
            (x: 0.62, width: 15, height: 9, windows: 1),
        ]
        // The order the windows light up in, so it doesn't sweep from left to right.
        let order = [3, 0, 5, 2, 6, 1, 4]

        var walls = Path()
        var windows: [CGRect] = []
        for house in houses {
            let center = size.width * CGFloat(house.x)
            let left = center - house.width / 2
            let top = horizon + 3 - house.height
            walls.addRect(CGRect(x: left, y: top, width: house.width, height: house.height + 3))
            walls.move(to: CGPoint(x: left - 2, y: top))
            walls.addLine(to: CGPoint(x: center, y: top - 6))
            walls.addLine(to: CGPoint(x: left + house.width + 2, y: top))
            walls.closeSubpath()
            for index in 0..<house.windows {
                let shift: CGFloat = house.windows == 1 ? 0 : (index == 0 ? -4 : 4)
                windows.append(CGRect(x: center + shift - 1.5, y: top + 2, width: 3, height: 3.6))
            }
        }
        context.fill(walls, with: .color(palette.ground))

        for (index, window) in windows.enumerated() {
            let level = windowLevel(order[index], of: windows.count, in: scene, palette: palette)
            guard level > 0 else { continue }
            drawGlow(
                in: &context,
                at: CGPoint(x: window.midX, y: window.midY),
                radius: 8,
                color: Color(hex: 0xFFC765),
                opacity: 0.5 * level
            )
            context.fill(Path(window), with: .color(Color(hex: 0xFFDB8C).opacity(level)))
        }
    }

    /// Imsak: a thin line of light along the horizon, the first sign of dawn.
    private func drawDawnLine(in context: GraphicsContext, size: CGSize, horizon: CGFloat, progress: Double) {
        let spread = stage(from: 1, lasting: 6)
        let width = Double(size.width)
        drawSoftEllipse(
            in: context,
            at: CGPoint(x: width * 0.46, y: Double(horizon)),
            radiusX: width * (0.1 + 0.5 * spread),
            radiusY: 12 + 8 * progress,
            color: Color(hex: 0xE6DCFF),
            opacity: (0.55 + 0.3 * progress) * spread
        )
    }

    /// Iftar: little paper lanterns rise from behind the village and fade out near the top.
    private func drawSkyLanterns(in context: inout GraphicsContext, size: CGSize, horizon: CGFloat) {
        let lights: [(x: Double, offset: Double, scale: Double)] = [
            (x: 0.46, offset: 0.12, scale: 1),
            (x: 0.53, offset: 0.58, scale: 0.8),
            (x: 0.59, offset: 0.33, scale: 1.1),
            (x: 0.65, offset: 0.80, scale: 0.85),
            (x: 0.50, offset: 0.90, scale: 0.7),
            (x: 0.62, offset: 0.05, scale: 0.75),
        ]
        let lowest = Double(horizon) - 4
        let highest = 28.0
        for light in lights {
            let progress = (time / 18 + light.offset).truncatingRemainder(dividingBy: 1)
            let fade = min(progress / 0.15, (1 - progress) / 0.3, 1) * intro
            let x = Double(size.width) * light.x + 5 * sin(time * 0.5 + light.offset * 9)
            let y = lowest - (lowest - highest) * progress
            let width = 5 * light.scale
            let height = 6.5 * light.scale

            drawGlow(
                in: &context,
                at: CGPoint(x: x, y: y),
                radius: 11 * light.scale,
                color: Color(hex: 0xFFB04A),
                opacity: 0.7 * fade
            )
            context.fill(
                Path(roundedRect: CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height), cornerRadius: 1.6),
                with: .color(Color(hex: 0xFFE0A0).opacity(fade))
            )
        }
    }

    // MARK: Prayer scenes

    /// 0 → 1 over part of the timeline, eased at both ends. Already finished with Reduce Motion on.
    private func stage(from start: Double, lasting duration: Double) -> Double {
        guard !isStill else { return 1 }
        let value = min(max((time - start) / duration, 0), 1)
        return value * value * (3 - 2 * value)
    }

    /// Subuh: light spreads out along the horizon from where the sun will rise.
    private func drawFirstLight(in context: GraphicsContext, size: CGSize, horizon: CGFloat) {
        let spread = stage(from: 0.4, lasting: 6)
        let width = Double(size.width)
        drawSoftEllipse(
            in: context,
            at: CGPoint(x: width * 0.46, y: Double(horizon)),
            radiusX: width * (0.15 + 0.45 * spread),
            radiusY: 22 + 18 * spread,
            color: Color(hex: 0xFFCFA0),
            opacity: 0.2 + 0.4 * spread
        )
    }

    /// Subuh: thin mist sways along the ground, in front of the mosque.
    private func drawMist(in context: GraphicsContext, size: CGSize, horizon: CGFloat) {
        let width = Double(size.width)
        let bands: [(x: Double, lift: Double, radiusX: Double, radiusY: Double, offset: Double)] = [
            (x: 0.32, lift: 5, radiusX: 120, radiusY: 8, offset: 0),
            (x: 0.66, lift: 9, radiusX: 105, radiusY: 7, offset: 2.1),
            (x: 0.90, lift: 4, radiusX: 95, radiusY: 9, offset: 4.2),
        ]
        for band in bands {
            let sway = 26 * sin(time * 0.22 + band.offset)
            drawSoftEllipse(
                in: context,
                at: CGPoint(x: width * band.x + sway, y: Double(horizon) - band.lift),
                radiusX: band.radiusX,
                radiusY: band.radiusY,
                color: Color(hex: 0xFFE9E0),
                opacity: 0.42 * intro
            )
        }
    }

    /// Dzuhur and Jumat: wide, faint rays that turn about two degrees a second.
    private func drawRays(in context: inout GraphicsContext, size: CGSize, horizon: CGFloat, palette: SkyPalette) {
        let center = sunPosition(moment.sunProgress * intro, size: size, horizon: horizon)
        let length = 100.0
        let halfWidth = 0.08
        var rays = Path()
        for index in 0..<12 {
            let angle = time * 0.04 + Double(index) * Double.pi / 6
            rays.move(to: center)
            rays.addLine(to: point(from: center, angle: angle - halfWidth, distance: length))
            rays.addLine(to: point(from: center, angle: angle + halfWidth, distance: length))
            rays.closeSubpath()
        }
        context.fill(
            rays,
            with: .radialGradient(
                Gradient(colors: [palette.glow.opacity(0.6 * intro), palette.glow.opacity(0)]),
                center: center,
                startRadius: 10,
                endRadius: CGFloat(length)
            )
        )
    }

    /// Jumat: faint rings spread from both minarets, like the call to prayer carrying across the city.
    private func drawRings(in context: inout GraphicsContext, mosqueX: CGFloat, horizon: CGFloat) {
        let period = 4.5
        for side: CGFloat in [-42, 42] {
            let center = CGPoint(x: mosqueX + side, y: horizon - 36)
            for index in 0..<2 {
                let shift = Double(index) * 0.5
                let progress = isStill ? 0.3 + shift : (time / period + shift).truncatingRemainder(dividingBy: 1)
                let opacity = 0.55 * sin(Double.pi * progress) * intro
                context.stroke(
                    circle(at: center, radius: 4 + 28 * progress),
                    with: .color(.white.opacity(opacity)),
                    lineWidth: 1
                )
            }
        }
    }

    /// Ashar: a small flock glides past the sun and off to the side, once.
    private func drawBirds(in context: inout GraphicsContext, size: CGSize, palette: SkyPalette) {
        let progress = isStill ? 0.45 : (time - 1.2) / 11
        guard progress > 0, progress < 1 else { return }

        let width = Double(size.width)
        let leadX = width * 0.44 + (width * 0.56 + 50) * progress
        let leadY = 78 - 38 * progress
        let opacity = min(progress / 0.12, 1) * 0.85
        let flock: [(dx: Double, dy: Double, span: Double)] = [
            (dx: 0, dy: 0, span: 5.5),
            (dx: -13, dy: 5, span: 4.8),
            (dx: -15, dy: -6, span: 4.6),
            (dx: -27, dy: 9, span: 4.2),
            (dx: -31, dy: -3, span: 4),
        ]
        var birds = Path()
        for (index, bird) in flock.enumerated() {
            let offset = Double(index) * 1.3
            let x = leadX + bird.dx
            let y = leadY + bird.dy + 1.5 * sin(time * 0.9 + offset)
            // Mostly gliding: the wings barely move.
            let wing = 2.2 + 1.1 * sin(time * 3 + offset)
            birds.move(to: CGPoint(x: x - bird.span, y: y - wing))
            birds.addQuadCurve(
                to: CGPoint(x: x, y: y),
                control: CGPoint(x: x - bird.span * 0.4, y: y - wing * 1.2)
            )
            birds.addQuadCurve(
                to: CGPoint(x: x + bird.span, y: y - wing),
                control: CGPoint(x: x + bird.span * 0.4, y: y - wing * 1.2)
            )
        }
        context.stroke(
            birds,
            with: .color(palette.ground.opacity(opacity)),
            style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round)
        )
    }

    /// Maghrib: lanterns on a string beside the mosque light up one by one, then stay lit.
    private func drawLanterns(in context: inout GraphicsContext, size: CGSize, mosqueX: CGFloat, horizon: CGFloat, palette: SkyPalette) {
        let start = CGPoint(x: size.width * 0.47, y: horizon - 30)
        let end = CGPoint(x: mosqueX - 42, y: horizon - 26)
        let sag = CGPoint(x: (start.x + end.x) / 2, y: horizon - 12)

        var string = Path()
        string.move(to: CGPoint(x: start.x, y: horizon + 4))
        string.addLine(to: start)
        string.addQuadCurve(to: end, control: sag)
        context.stroke(string, with: .color(palette.ground), lineWidth: 1.2)

        let count = 4
        for index in 0..<count {
            let t = CGFloat(index + 1) / CGFloat(count + 1)
            let knot = quadPoint(start, sag, end, t)
            let body = CGRect(x: knot.x - 2.5, y: knot.y + 2, width: 5, height: 7)
            let lit = stage(from: 1.2 + Double(index) * 0.7, lasting: 0.9)
            let flicker = 1 + 0.08 * sin(time * 2.2 + Double(index) * 1.7)

            drawGlow(
                in: &context,
                at: CGPoint(x: body.midX, y: body.midY),
                radius: 15 * flicker,
                color: Color(hex: 0xFFD27A),
                opacity: 0.75 * lit
            )
            let lantern = Path(roundedRect: body, cornerRadius: 1.8)
            context.fill(lantern, with: .color(palette.ground))
            context.fill(lantern, with: .color(Color(hex: 0xFFD98A).opacity(lit)))
            context.fill(
                Path(CGRect(x: knot.x - 1.5, y: knot.y, width: 3, height: 2.5)),
                with: .color(palette.ground)
            )
        }
    }

    /// Isya: one shooting star, a couple of seconds after the panel opens.
    private func drawShootingStar(in context: inout GraphicsContext, size: CGSize) {
        let progress = (time - 1.8) / 1.3
        guard !isStill, progress > 0, progress < 1 else { return }

        let width = Double(size.width)
        func position(_ value: Double) -> CGPoint {
            CGPoint(x: width * (0.95 - 0.32 * value), y: 30 + 24 * value)
        }
        let head = position(progress)
        let tail = position(max(progress - 0.35, 0))
        let opacity = sin(Double.pi * progress)

        var trail = Path()
        trail.move(to: tail)
        trail.addLine(to: head)
        context.stroke(
            trail,
            with: .linearGradient(
                Gradient(colors: [.white.opacity(0), .white.opacity(opacity)]),
                startPoint: tail,
                endPoint: head
            ),
            style: StrokeStyle(lineWidth: 1.4, lineCap: .round)
        )
        context.fill(circle(at: head, radius: 1.4), with: .color(.white.opacity(opacity)))
    }

    /// A soft-edged ellipse: a round glow, squashed.
    private func drawSoftEllipse(in context: GraphicsContext, at center: CGPoint, radiusX: Double, radiusY: Double, color: Color, opacity: Double) {
        var squashed = context
        squashed.translateBy(x: center.x, y: center.y)
        squashed.scaleBy(x: 1, y: CGFloat(radiusY / radiusX))
        drawGlow(in: &squashed, at: .zero, radius: radiusX, color: color, opacity: opacity)
    }

    private func point(from center: CGPoint, angle: Double, distance: Double) -> CGPoint {
        CGPoint(x: Double(center.x) + distance * cos(angle), y: Double(center.y) + distance * sin(angle))
    }

    private func quadPoint(_ start: CGPoint, _ control: CGPoint, _ end: CGPoint, _ t: CGFloat) -> CGPoint {
        let a = (1 - t) * (1 - t)
        let b = 2 * (1 - t) * t
        let c = t * t
        return CGPoint(
            x: a * start.x + b * control.x + c * end.x,
            y: a * start.y + b * control.y + c * end.y
        )
    }

    // MARK: Ground

    private func drawMosque(in context: inout GraphicsContext, centerX: CGFloat, base: CGFloat, palette: SkyPalette) {
        let bodyTop = base - 20
        var mosque = Path()

        mosque.addRect(CGRect(x: centerX - 32, y: bodyTop, width: 64, height: 24))
        addDome(to: &mosque, centerX: centerX, bottom: bodyTop + 1, halfWidth: 17, height: 25)
        addDome(to: &mosque, centerX: centerX - 24, bottom: bodyTop + 1, halfWidth: 7, height: 10)
        addDome(to: &mosque, centerX: centerX + 24, bottom: bodyTop + 1, halfWidth: 7, height: 10)
        // Finial on the main dome.
        mosque.addRect(CGRect(x: centerX - 0.6, y: bodyTop - 30, width: 1.2, height: 7))
        mosque.addEllipse(in: CGRect(x: centerX - 1.6, y: bodyTop - 32, width: 3.2, height: 3.2))

        for minaretX in [centerX - 42, centerX + 42] {
            mosque.addRect(CGRect(x: minaretX - 2.5, y: base - 44, width: 5, height: 48))
            mosque.addRect(CGRect(x: minaretX - 4.5, y: base - 35, width: 9, height: 2.5))
            mosque.move(to: CGPoint(x: minaretX - 3.5, y: base - 44))
            mosque.addLine(to: CGPoint(x: minaretX, y: base - 55))
            mosque.addLine(to: CGPoint(x: minaretX + 3.5, y: base - 44))
            mosque.closeSubpath()
        }
        context.fill(mosque, with: .color(palette.ground))

        let lights: Double = prayer == nil ? palette.lights : 1
        guard lights > 0 else { return }
        var windows = Path()
        for offset: CGFloat in [-20, 0, 20] {
            windows.addRoundedRect(
                in: CGRect(x: centerX + offset - 2.5, y: bodyTop + 5, width: 5, height: 9),
                cornerSize: CGSize(width: 2.5, height: 2.5)
            )
        }
        context.fill(windows, with: .color(Color(hex: 0xFFD27A).opacity(lights)))
    }

    /// Onion dome: bulges past its base, then curves up to a point.
    private func addDome(to path: inout Path, centerX: CGFloat, bottom: CGFloat, halfWidth: CGFloat, height: CGFloat) {
        let tip = CGPoint(x: centerX, y: bottom - height)
        path.move(to: CGPoint(x: centerX - halfWidth, y: bottom))
        path.addCurve(
            to: tip,
            control1: CGPoint(x: centerX - halfWidth * 1.4, y: bottom - height * 0.65),
            control2: CGPoint(x: centerX - halfWidth * 0.3, y: bottom - height * 0.75)
        )
        path.addCurve(
            to: CGPoint(x: centerX + halfWidth, y: bottom),
            control1: CGPoint(x: centerX + halfWidth * 0.3, y: bottom - height * 0.75),
            control2: CGPoint(x: centerX + halfWidth * 1.4, y: bottom - height * 0.65)
        )
        path.closeSubpath()
    }

    private func drawGround(in context: inout GraphicsContext, size: CGSize, horizon: CGFloat, palette: SkyPalette) {
        var ground = Path()
        ground.move(to: CGPoint(x: 0, y: horizon + 1))
        ground.addCurve(
            to: CGPoint(x: size.width, y: horizon + 2),
            control1: CGPoint(x: size.width * 0.3, y: horizon - 5),
            control2: CGPoint(x: size.width * 0.6, y: horizon + 6)
        )
        ground.addLine(to: CGPoint(x: size.width, y: size.height))
        ground.addLine(to: CGPoint(x: 0, y: size.height))
        ground.closeSubpath()
        context.fill(ground, with: .color(palette.ground))
    }

    /// Darkens the sky behind the headline and city name, so white text is readable at any time of day.
    private func drawTextShade(in context: inout GraphicsContext, size: CGSize) {
        let full = Path(CGRect(origin: .zero, size: size))
        guard !isFullScreen else {
            context.fill(full, with: .color(.black.opacity(0.5)))
            return
        }
        context.fill(
            full,
            with: .linearGradient(
                Gradient(colors: [.black.opacity(0.38), .black.opacity(0)]),
                startPoint: .zero,
                endPoint: CGPoint(x: size.width * 0.55, y: 0)
            )
        )
        context.fill(
            full,
            with: .linearGradient(
                Gradient(colors: [.black.opacity(0.22), .black.opacity(0)]),
                startPoint: .zero,
                endPoint: CGPoint(x: 0, y: 36)
            )
        )
    }

    private func circle(at center: CGPoint, radius: Double) -> Path {
        let r = CGFloat(radius)
        return Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
    }
}
