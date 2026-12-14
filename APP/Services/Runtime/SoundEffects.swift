import AVFAudio
import SwiftUI

enum UISound: String, CaseIterable {
    case press
    case tap
    case tick
    case tab
    case copy
    case rise
    case fall
    case dismiss
    case success
    case error
    case attention
    case page
    case pop
    case refresh
    case swipe
    case scan
    case warning
    case sparkle
    case drop
    case charge
    case unlock
    case swish
    case bloom
    case knock
    case chime
    case alert
    case laser
    case bubble
    case swoosh
}

enum SoundMode: String, CaseIterable, Identifiable {
    case standard
    case crisp
    case soft
    case mechanical

    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .standard: return "default"
        case .crisp: return "sound_mode_crisp"
        case .soft: return "sound_mode_soft"
        case .mechanical: return "sound_mode_mechanical"
        }
    }

    var subtitleKey: String {
        switch self {
        case .standard: return "sound_mode_standard_sub"
        case .crisp: return "sound_mode_crisp_sub"
        case .soft: return "sound_mode_soft_sub"
        case .mechanical: return "sound_mode_mechanical_sub"
        }
    }

    var pitchScale: Double {
        switch self {
        case .standard: return 1
        case .crisp: return 1.12
        case .soft: return 0.92
        case .mechanical: return 0.98
        }
    }

    var ringScale: Double {
        switch self {
        case .standard: return 1
        case .crisp: return 0.82
        case .soft: return 1.3
        case .mechanical: return 0.55
        }
    }

    var clickScale: Double {
        switch self {
        case .standard: return 1
        case .crisp: return 1.15
        case .soft: return 0.6
        case .mechanical: return 1.45
        }
    }

    var noiseScale: Double {
        switch self {
        case .standard: return 1
        case .crisp: return 1.05
        case .soft: return 0.75
        case .mechanical: return 1.2
        }
    }

    var peakScale: Double {
        switch self {
        case .standard: return 1
        case .crisp: return 0.95
        case .soft: return 0.9
        case .mechanical: return 1
        }
    }
}

enum SoundSample: String, CaseIterable, Identifiable {
    case tap
    case tick
    case pop
    case copy
    case success
    case warning
    case sparkle
    case chime

    var id: String { rawValue }

    var sound: UISound {
        switch self {
        case .tap: return .tap
        case .tick: return .tick
        case .pop: return .pop
        case .copy: return .copy
        case .success: return .success
        case .warning: return .warning
        case .sparkle: return .sparkle
        case .chime: return .chime
        }
    }

    var titleKey: String {
        switch self {
        case .tap: return "sound_sample_tap"
        case .tick: return "sound_sample_tick"
        case .pop: return "sound_sample_pop"
        case .copy: return "sound_sample_copy"
        case .success: return "sound_sample_success"
        case .warning: return "sound_sample_warning"
        case .sparkle: return "sound_sample_sparkle"
        case .chime: return "sound_sample_chime"
        }
    }

    var symbol: String {
        switch self {
        case .tap: return "hand.tap.fill"
        case .tick: return "timer"
        case .pop: return "circle.dotted"
        case .copy: return "doc.on.doc.fill"
        case .success: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .sparkle: return "sparkles"
        case .chime: return "bell.fill"
        }
    }
}

enum SoundEffects {
    static let enabledKey = "soundEffects"
    static let volumeKey = "soundVolume"
    static let modeKey = "soundMode"
    static let tabSwitchKey = "soundTabSwitch"

    static var mode: SoundMode {
        guard let raw = UserDefaults.standard.string(forKey: modeKey),
              let mode = SoundMode(rawValue: raw) else { return .standard }
        return mode
    }

    static func setMode(_ mode: SoundMode) {
        UserDefaults.standard.set(mode.rawValue, forKey: modeKey)
        queue.async {
            players.removeAll()
            configureSession()
        }
    }

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    static var isTabSwitchSoundEnabled: Bool {
        UserDefaults.standard.object(forKey: tabSwitchKey) as? Bool ?? true
    }

    static var volume: Double {
        let stored = UserDefaults.standard.object(forKey: volumeKey) as? Double ?? 1
        return min(1, max(0, stored))
    }

    static func setVolume(_ value: Double) {
        let clamped = min(1, max(0, value))
        UserDefaults.standard.set(clamped, forKey: volumeKey)
        queue.async {
            for player in players.values {
                player.volume = Float(clamped)
            }
        }
    }

    static func play(_ sound: UISound) {
        if sound == .tab, !isTabSwitchSoundEnabled { return }
        guard isEnabled else { return }
        queue.async {
            guard let player = player(for: sound) else { return }
            player.volume = Float(volume)
            player.currentTime = 0
            player.play()
        }
    }

    static func prepare() {
        queue.async {
            configureSession()
            for sound in UISound.allCases {
                _ = player(for: sound)
            }
        }
    }

    static func prepareDeferred(after delay: TimeInterval = 1.5) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            prepare()
        }
    }

    private static let queue = DispatchQueue(label: "SoundEffects", qos: .userInteractive)
    private static var players: [UISound: AVAudioPlayer] = [:]
    private static var sessionReady = false

    private static func player(for sound: UISound) -> AVAudioPlayer? {
        if let player = players[sound] { return player }
        configureSession()
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("SoundEffects", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("\(sound.rawValue).wav")
        guard (try? sound.wav.write(to: url, options: .atomic)) != nil,
              let player = try? AVAudioPlayer(contentsOf: url) else { return nil }
        player.prepareToPlay()
        player.volume = Float(volume)
        players[sound] = player
        return player
    }

    private static func configureSession() {
        guard !sessionReady else { return }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            sessionReady = true
        } catch {
            sessionReady = false
        }
    }
}

extension View {
    func buttonStyle<S: PrimitiveButtonStyle>(_ style: S, sound: UISound) -> some View {
        buttonStyle(SoundingPrimitiveButtonStyle(base: style, sound: sound))
    }

    func buttonStyle<S: ButtonStyle>(_ style: S, sound: UISound) -> some View {
        buttonStyle(SoundingButtonStyle(base: style, sound: sound))
    }
}

private struct SoundingPrimitiveButtonStyle<Base: PrimitiveButtonStyle>: PrimitiveButtonStyle {
    var base: Base
    var sound: UISound

    func makeBody(configuration: Configuration) -> some View {
        Button(role: configuration.role) {
            SoundEffects.play(sound)
            configuration.trigger()
        } label: {
            configuration.label
        }
        .buttonStyle(base)
    }
}

struct SoundingButtonStyle<Base: ButtonStyle>: PrimitiveButtonStyle {
    var base: Base
    var sound: UISound

    func makeBody(configuration: Configuration) -> some View {
        Button(role: configuration.role) {
            SoundEffects.play(sound)
            configuration.trigger()
        } label: {
            configuration.label
        }
        .buttonStyle(base)
    }
}

struct SoundingToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(isOn: Binding(
            get: { configuration.isOn },
            set: { isOn in
                configuration.$isOn.wrappedValue = isOn
                SoundEffects.play(isOn ? .rise : .fall)
            }
        )) {
            configuration.label
        }
        .toggleStyle(.switch)
    }
}

private struct Note {
    var at: Double = 0
    var pitch: Double
    var slidesTo: Double? = nil
    var glide: Double = 0
    var ring: Double
    var level: Double = 1
    var attack: Double = 0.002
    var overtones: [Overtone] = []
}

private struct Overtone {
    var ratio: Double
    var level: Double
    var ring: Double
}

private extension Overtone {
    static let wood = [Overtone(ratio: 2, level: 0.3, ring: 0.6),
                       Overtone(ratio: 3, level: 0.08, ring: 0.4)]
    static let mallet = [Overtone(ratio: 2, level: 0.28, ring: 0.55),
                         Overtone(ratio: 3, level: 0.1, ring: 0.35),
                         Overtone(ratio: 4.2, level: 0.05, ring: 0.25)]
    static let glass = [Overtone(ratio: 2.0, level: 0.22, ring: 0.5),
                        Overtone(ratio: 3.01, level: 0.08, ring: 0.3),
                        Overtone(ratio: 5.4, level: 0.035, ring: 0.15)]
    static let muted = [Overtone(ratio: 2, level: 0.45, ring: 0.45),
                        Overtone(ratio: 3, level: 0.12, ring: 0.3)]
}

private struct NoiseSweep {
    var at: Double = 0
    var duration: Double
    var from: Double
    var to: Double
    var level: Double
    var attack: Double = 0.006
}

private struct Echo {
    var delay: Double
    var mix: Double
    var repeats: Int = 2
}

private struct Recipe {
    var notes: [Note] = []
    var click: Double = 0
    var length: Double
    var peak: Double
    var noise: [NoiseSweep] = []
    var echo: Echo? = nil
}

private extension UISound {
    var recipe: Recipe {
        switch self {
        case .press:
            return Recipe(
                notes: [Note(pitch: 640, slidesTo: 420, glide: 0.05, ring: 0.035,
                             attack: 0.001, overtones: Overtone.wood),
                        Note(pitch: 1760, ring: 0.018, level: 0.16, attack: 0.001)],
                click: 0.3, length: 0.18, peak: 0.5)
        case .tap:
            return Recipe(
                notes: [Note(pitch: 1900, slidesTo: 1450, glide: 0.012, ring: 0.012,
                             attack: 0.0008, overtones: [Overtone(ratio: 2, level: 0.25, ring: 0.5)])],
                click: 0.22, length: 0.07, peak: 0.32)
        case .tick:
            return Recipe(
                notes: [Note(pitch: 2600, slidesTo: 2250, glide: 0.006, ring: 0.006, attack: 0.0005)],
                click: 0.12, length: 0.04, peak: 0.2)
        case .tab:
            return Recipe(
                notes: [Note(pitch: 560, slidesTo: 720, glide: 0.018, ring: 0.032,
                             level: 0.8, attack: 0.001, overtones: Overtone.wood),
                        Note(pitch: 2240, ring: 0.01, level: 0.14, attack: 0.0006)],
                click: 0.16, length: 0.12, peak: 0.23)
        case .copy:
            return Recipe(
                notes: [Note(pitch: 1567.98, ring: 0.045, overtones: Overtone.glass),
                        Note(at: 0.05, pitch: 2093, ring: 0.06, overtones: Overtone.glass)],
                length: 0.22, peak: 0.3)
        case .rise:
            return Recipe(
                notes: [Note(pitch: 990, ring: 0.04, overtones: [Overtone(ratio: 2, level: 0.2, ring: 0.5)]),
                        Note(at: 0.05, pitch: 1480, ring: 0.07, overtones: [Overtone(ratio: 2, level: 0.2, ring: 0.5)])],
                length: 0.26, peak: 0.3)
        case .fall:
            return Recipe(
                notes: [Note(pitch: 1480, ring: 0.04, overtones: [Overtone(ratio: 2, level: 0.2, ring: 0.5)]),
                        Note(at: 0.05, pitch: 990, ring: 0.07, overtones: [Overtone(ratio: 2, level: 0.2, ring: 0.5)])],
                length: 0.26, peak: 0.26)
        case .dismiss:
            return Recipe(
                notes: [Note(pitch: 1150, slidesTo: 540, glide: 0.09, ring: 0.05, attack: 0.003,
                             overtones: [Overtone(ratio: 2, level: 0.15, ring: 0.5)])],
                length: 0.2, peak: 0.24)
        case .success:
            let pitches = [880.0, 1108.73, 1318.51, 1760]
            let notes = pitches.enumerated().map { i, pitch in
                Note(at: Double(i) * 0.075, pitch: pitch, ring: i == 3 ? 0.42 : 0.16,
                     level: 0.8 + Double(i) * 0.065, overtones: Overtone.mallet)
            }
            return Recipe(notes: notes, length: 1.35, peak: 0.5)
        case .error:
            return Recipe(
                notes: [Note(pitch: 659.25, slidesTo: 650, glide: 0.1, ring: 0.11,
                             attack: 0.004, overtones: Overtone.muted),
                        Note(at: 0.14, pitch: 523.25, slidesTo: 512, glide: 0.25, ring: 0.2,
                             attack: 0.004, overtones: Overtone.muted)],
                length: 0.95, peak: 0.52)
        case .attention:
            return Recipe(
                notes: [Note(pitch: 784, ring: 0.05, level: 0.55, overtones: Overtone.glass),
                        Note(at: 0.065, pitch: 1046.5, ring: 0.34, overtones: Overtone.glass)],
                length: 1.2, peak: 0.45)
        case .page:
            return Recipe(
                notes: [Note(pitch: 2200, slidesTo: 1500, glide: 0.05, ring: 0.02, level: 0.35,
                             attack: 0.001, overtones: [Overtone(ratio: 2, level: 0.15, ring: 0.4)])],
                length: 0.24, peak: 0.4,
                noise: [NoiseSweep(duration: 0.15, from: 900, to: 5200, level: 0.42, attack: 0.008)])
        case .pop:
            return Recipe(
                notes: [Note(pitch: 380, slidesTo: 780, glide: 0.03, ring: 0.055, attack: 0.001,
                             overtones: [Overtone(ratio: 2, level: 0.2, ring: 0.5),
                                         Overtone(ratio: 3, level: 0.06, ring: 0.3)])],
                click: 0.25, length: 0.18, peak: 0.42)
        case .refresh:
            return Recipe(
                notes: [Note(pitch: 1046.5, ring: 0.16, level: 0.7, overtones: Overtone.glass),
                        Note(at: 0.05, pitch: 1318.51, ring: 0.2, level: 0.8, overtones: Overtone.glass),
                        Note(at: 0.1, pitch: 1567.98, ring: 0.32, level: 0.9, overtones: Overtone.glass),
                        Note(at: 0.16, pitch: 2093, ring: 0.2, level: 0.35, overtones: Overtone.glass)],
                length: 0.75, peak: 0.36,
                noise: [NoiseSweep(at: 0.02, duration: 0.32, from: 1800, to: 6200, level: 0.08, attack: 0.06)])
        case .swipe:
            return Recipe(
                notes: [Note(at: 0.03, pitch: 150, slidesTo: 85, glide: 0.18, ring: 0.16, attack: 0.002,
                             overtones: [Overtone(ratio: 2, level: 0.3, ring: 0.5),
                                         Overtone(ratio: 3, level: 0.1, ring: 0.3)])],
                click: 0.08, length: 0.38, peak: 0.5,
                noise: [NoiseSweep(duration: 0.2, from: 6500, to: 500, level: 0.45, attack: 0.01)])
        case .scan:
            return Recipe(
                notes: [Note(pitch: 1760, ring: 0.07, level: 0.9, overtones: Overtone.glass),
                        Note(at: 0.02, pitch: 2349.32, ring: 0.04, level: 0.3, overtones: Overtone.glass)],
                length: 1.0, peak: 0.4,
                echo: Echo(delay: 0.14, mix: 0.45, repeats: 2))
        case .warning:
            return Recipe(
                notes: [Note(pitch: 622.25, slidesTo: 610, glide: 0.08, ring: 0.1,
                             level: 0.9, attack: 0.004, overtones: Overtone.muted),
                        Note(at: 0.14, pitch: 587.33, slidesTo: 575, glide: 0.12, ring: 0.16,
                             attack: 0.004, overtones: Overtone.muted)],
                length: 0.55, peak: 0.48)
        case .sparkle:
            let pitches = [2637.02, 3135.96, 3520.0, 4186.01, 4698.64]
            let notes = pitches.enumerated().map { i, pitch in
                Note(at: Double(i) * 0.035, pitch: pitch,
                     ring: 0.06 + Double(i) * 0.02,
                     level: 0.55 - Double(i) * 0.05,
                     attack: 0.001, overtones: Overtone.glass)
            }
            return Recipe(notes: notes, length: 0.5, peak: 0.3,
                          noise: [NoiseSweep(at: 0.01, duration: 0.18, from: 4000, to: 9000,
                                             level: 0.04, attack: 0.04)])
        case .drop:
            return Recipe(
                notes: [Note(pitch: 620, slidesTo: 1500, glide: 0.04, ring: 0.08, attack: 0.001,
                             overtones: [Overtone(ratio: 2, level: 0.18, ring: 0.4)]),
                        Note(at: 0.085, pitch: 980, slidesTo: 2100, glide: 0.03, ring: 0.05,
                             level: 0.45, attack: 0.001,
                             overtones: [Overtone(ratio: 2, level: 0.12, ring: 0.4)])],
                length: 0.32, peak: 0.38)
        case .charge:
            return Recipe(
                notes: [Note(pitch: 110, slidesTo: 60, glide: 0.25, ring: 0.3, attack: 0.004,
                             overtones: [Overtone(ratio: 2, level: 0.35, ring: 0.6)]),
                        Note(pitch: 180, slidesTo: 720, glide: 0.22, ring: 0.2, level: 0.5,
                             attack: 0.01, overtones: [Overtone(ratio: 2, level: 0.2, ring: 0.5)])],
                length: 0.6, peak: 0.5,
                noise: [NoiseSweep(duration: 0.28, from: 300, to: 3200, level: 0.2, attack: 0.02)])
        case .unlock:
            return Recipe(
                notes: [Note(at: 0.09, pitch: 1046.5, ring: 0.28, level: 0.9, overtones: Overtone.mallet),
                        Note(at: 0.13, pitch: 1567.98, ring: 0.34, level: 0.8, overtones: Overtone.glass)],
                length: 0.65, peak: 0.45,
                noise: [NoiseSweep(duration: 0.012, from: 4000, to: 2500, level: 0.8, attack: 0.0005),
                        NoiseSweep(at: 0.055, duration: 0.01, from: 3000, to: 2000, level: 0.6, attack: 0.0005)])
        case .swish:
            return Recipe(
                notes: [Note(pitch: 1800, slidesTo: 1200, glide: 0.05, ring: 0.015,
                             level: 0.35, attack: 0.001)],
                length: 0.16, peak: 0.34,
                noise: [NoiseSweep(duration: 0.1, from: 5200, to: 1200, level: 0.45, attack: 0.004)])
        case .bloom:
            return Recipe(
                notes: [Note(pitch: 220, ring: 0.12, level: 0.7, overtones: Overtone.wood),
                        Note(at: 0.04, pitch: 440, ring: 0.18, level: 0.5,
                             overtones: [Overtone(ratio: 2, level: 0.15, ring: 0.5)]),
                        Note(at: 0.08, pitch: 880, ring: 0.22, level: 0.35, overtones: Overtone.glass)],
                length: 0.5, peak: 0.36)
        case .knock:
            return Recipe(
                notes: [Note(pitch: 190, slidesTo: 150, glide: 0.03, ring: 0.05,
                             attack: 0.001, overtones: Overtone.wood)],
                click: 0.45, length: 0.18, peak: 0.45)
        case .chime:
            return Recipe(
                notes: [Note(pitch: 1318.51, ring: 0.5, level: 0.8, overtones: Overtone.glass),
                        Note(at: 0.04, pitch: 1760, ring: 0.55, level: 0.75, overtones: Overtone.glass),
                        Note(at: 0.08, pitch: 2093, ring: 0.6, level: 0.65, overtones: Overtone.glass),
                        Note(at: 0.12, pitch: 2637.02, ring: 0.5, level: 0.4, overtones: Overtone.glass)],
                length: 1.6, peak: 0.4,
                echo: Echo(delay: 0.18, mix: 0.3, repeats: 2))
        case .alert:
            return Recipe(
                notes: [Note(pitch: 880, ring: 0.09, level: 0.85, attack: 0.003, overtones: Overtone.muted),
                        Note(at: 0.11, pitch: 740, ring: 0.1, level: 0.9, attack: 0.003, overtones: Overtone.muted),
                        Note(at: 0.22, pitch: 880, ring: 0.14, level: 0.95, attack: 0.003, overtones: Overtone.muted)],
                length: 0.55, peak: 0.5)
        case .laser:
            return Recipe(
                notes: [Note(pitch: 2400, slidesTo: 320, glide: 0.12, ring: 0.06, attack: 0.001,
                             overtones: [Overtone(ratio: 2, level: 0.3, ring: 0.4),
                                         Overtone(ratio: 3, level: 0.15, ring: 0.25)])],
                length: 0.3, peak: 0.42,
                noise: [NoiseSweep(duration: 0.15, from: 6000, to: 800, level: 0.2, attack: 0.003)])
        case .bubble:
            return Recipe(
                notes: [Note(pitch: 500, slidesTo: 900, glide: 0.025, ring: 0.04, attack: 0.001,
                             overtones: [Overtone(ratio: 2, level: 0.2, ring: 0.4)]),
                        Note(at: 0.07, pitch: 720, slidesTo: 1200, glide: 0.02, ring: 0.035,
                             level: 0.7, attack: 0.001,
                             overtones: [Overtone(ratio: 2, level: 0.15, ring: 0.4)])],
                click: 0.15, length: 0.22, peak: 0.38)
        case .swoosh:
            return Recipe(
                notes: [Note(pitch: 300, slidesTo: 900, glide: 0.25, ring: 0.15,
                             level: 0.25, attack: 0.02)],
                length: 0.42, peak: 0.38,
                noise: [NoiseSweep(duration: 0.32, from: 400, to: 4200, level: 0.45, attack: 0.05)])
        }
    }

    var wav: Data {
        Synth.wav(Synth.render(recipe))
    }
}

private enum Synth {
    static let rate = 44_100

    static func render(_ recipe: Recipe) -> [Int16] {
        let sr = Double(rate)
        let mode = SoundEffects.mode
        let count = Int(recipe.length * sr)
        var mix = [Double](repeating: 0, count: count)

        for note in recipe.notes {
            let ring = note.ring * mode.ringScale
            let first = Int(note.at * sr)
            let last = min(count, first + Int(ring * 9 * sr))
            guard first < last else { continue }
            let partials = [Overtone(ratio: 1, level: 1, ring: 1)] + note.overtones
            var phase = 0.0
            for i in first..<last {
                let t = Double(i - first) / sr
                var pitch = note.pitch
                if let target = note.slidesTo, note.glide > 0 {
                    pitch *= pow(target / note.pitch, min(t / note.glide, 1))
                }
                pitch *= mode.pitchScale
                phase += 2 * .pi * pitch / sr
                let swell = t < note.attack ? pow(sin(.pi / 2 * t / note.attack), 2) : 1
                var sample = 0.0
                for partial in partials {
                    sample += partial.level * sin(phase * partial.ratio)
                        * exp(-t / (ring * partial.ring))
                }
                mix[i] += note.level * swell * sample
            }
        }

        for sweep in recipe.noise {
            addNoise(sweep, to: &mix, count: count)
        }

        let click = recipe.click * mode.clickScale
        if click > 0 {
            var seed: UInt32 = 0x9E37_79B9
            var previous = 0.0
            for i in 0..<min(count, rate / 100) {
                seed = seed &* 1_664_525 &+ 1_013_904_223
                let noise = Double(seed) / Double(UInt32.max) * 2 - 1
                mix[i] += click * (noise - previous) * exp(-Double(i) / sr / 0.0012)
                previous = noise
            }
        }

        if let echo = recipe.echo {
            let dry = mix
            for repeatIndex in 1...max(1, echo.repeats) {
                let offset = Int(echo.delay * Double(repeatIndex) * sr)
                guard offset < count else { break }
                let gain = pow(echo.mix, Double(repeatIndex))
                for i in offset..<count {
                    mix[i] += dry[i - offset] * gain
                }
            }
        }

        let fade = min(count, Int(0.008 * sr))
        for i in 0..<fade {
            mix[count - 1 - i] *= Double(i) / Double(fade)
        }

        let loudest = mix.lazy.map(abs).max() ?? 0
        let scale = loudest > 0 ? recipe.peak * mode.peakScale / loudest * SoundEffects.volume : 0
        return mix.map { Int16(max(-1, min(1, $0 * scale)) * Double(Int16.max)) }
    }

    private static func addNoise(_ sweep: NoiseSweep, to mix: inout [Double], count: Int) {
        let sr = Double(rate)
        let start = Int(sweep.at * sr)
        let length = min(count - start, Int(sweep.duration * sr))
        guard start >= 0, length > 0 else { return }

        let mode = SoundEffects.mode
        var track = [Double](repeating: 0, count: length)
        var seed: UInt32 = 0x1234_5678
        var fast = 0.0
        var slow = 0.0
        for i in 0..<length {
            let progress = Double(i) / Double(length)
            let cutoff = sweep.from * pow(sweep.to / sweep.from, progress) * mode.pitchScale
            let fastAlpha = 1 - exp(-2 * .pi * cutoff / sr)
            let slowAlpha = 1 - exp(-2 * .pi * cutoff * 0.35 / sr)
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let white = Double(seed) / Double(UInt32.max) * 2 - 1
            fast += fastAlpha * (white - fast)
            slow += slowAlpha * (fast - slow)
            let band = fast - slow
            let t = Double(i) / sr
            let envelope = t < sweep.attack ? t / sweep.attack
                : exp(-(t - sweep.attack) * 6 / sweep.duration)
            track[i] = band * envelope
        }

        let loudest = track.lazy.map(abs).max() ?? 0
        guard loudest > 0 else { return }
        let scale = sweep.level * mode.noiseScale / loudest
        for i in 0..<length {
            mix[start + i] += track[i] * scale
        }
    }

    static func wav(_ samples: [Int16]) -> Data {
        var data = Data()
        func put<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        let bytes = UInt32(samples.count * 2)
        data.append(contentsOf: Array("RIFF".utf8)); put(36 + bytes)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8)); put(UInt32(16))
        put(UInt16(1))
        put(UInt16(1))
        put(UInt32(rate))
        put(UInt32(rate * 2))
        put(UInt16(2))
        put(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); put(bytes)
        for sample in samples { put(sample) }
        return data
    }
}
