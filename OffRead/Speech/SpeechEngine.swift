import AVFoundation
import Foundation
import Observation

struct Voice: Identifiable, Sendable {
    let id: String
    let name: String
    let language: String
}

struct SpeechOptions: Equatable, Sendable {
    var voiceID: String
    var rate: Double
    var pitch: Double
}

@MainActor @Observable
final class Preferences {
    private let defaults = UserDefaults.standard
    var options: SpeechOptions {
        didSet {
            defaults.set(options.voiceID, forKey: "voiceID")
            defaults.set(options.rate, forKey: "rate")
            defaults.set(options.pitch, forKey: "pitch")
        }
    }
    var highlight: Bool {
        didSet { defaults.set(highlight, forKey: "highlight") }
    }
    var keepAwake: Bool {
        didSet { defaults.set(keepAwake, forKey: "keepAwake") }
    }

    init() {
        let store = UserDefaults.standard
        store.register(defaults: ["rate": 0.5, "pitch": 1.0, "highlight": true])
        options = SpeechOptions(voiceID: store.string(forKey: "voiceID") ?? "",
                                rate: store.double(forKey: "rate"), pitch: store.double(forKey: "pitch"))
        highlight = store.bool(forKey: "highlight")
        keepAwake = store.bool(forKey: "keepAwake")
    }
}

@MainActor
protocol SpeechEngine: AnyObject {
    var voices: [Voice] { get }
    func speak(_ sentence: String, options: SpeechOptions, finished: @escaping @MainActor () -> Void)
    func pause() -> Bool
    func resume() -> Bool
    func stop()
    func export(_ sentences: [String], options: SpeechOptions,
                progress: @escaping @MainActor (Double) -> Void) async throws -> URL
}

@MainActor
final class SystemSpeechEngine: NSObject, SpeechEngine, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var current: AVSpeechUtterance?
    private var completion: (@MainActor () -> Void)?

    override init() {
        super.init()
        synthesizer.usesApplicationAudioSession = true
        synthesizer.delegate = self
    }

    var voices: [Voice] {
        AVSpeechSynthesisVoice.speechVoices().map { voice in
            let suffix: String
            switch voice.quality {
            case .enhanced: suffix = " (Enhanced)"
            case .premium: suffix = " (Premium)"
            default: suffix = ""
            }
            return Voice(id: voice.identifier, name: voice.name + suffix, language: voice.language)
        }
    }

    static func utterance(_ sentence: String, options: SpeechOptions) -> AVSpeechUtterance {
        let utterance = AVSpeechUtterance(string: sentence)
        if !options.voiceID.isEmpty {
            utterance.voice = AVSpeechSynthesisVoice(identifier: options.voiceID)
        }
        utterance.rate = Float(options.rate)
        utterance.pitchMultiplier = Float(options.pitch)
        return utterance
    }

    func speak(_ sentence: String, options: SpeechOptions, finished: @escaping @MainActor () -> Void) {
        stop()
        let utterance = Self.utterance(sentence, options: options)
        current = utterance
        completion = finished
        synthesizer.speak(utterance)
    }

    func pause() -> Bool { synthesizer.pauseSpeaking(at: .immediate) }
    func resume() -> Bool { synthesizer.continueSpeaking() }

    func stop() {
        completion = nil
        current = nil
        synthesizer.stopSpeaking(at: .immediate)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer,
                                       didFinish utterance: AVSpeechUtterance) {
        // Never transfer an AVFoundation object from the delegate queue.
        let id = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, let current = self.current, ObjectIdentifier(current) == id else { return }
            let done = self.completion
            self.completion = nil
            self.current = nil
            done?()
        }
    }

    func export(_ sentences: [String], options: SpeechOptions,
                progress: @escaping @MainActor (Double) -> Void) async throws -> URL {
        try await NarrationExporter().render(sentences, options: options, progress: progress)
    }
}
