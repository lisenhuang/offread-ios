import AVFoundation
import Foundation
import Observation
import SwiftData

struct Narration: Identifiable {
    let url: URL
    var id: URL { url }
}

@MainActor @Observable
final class Player {
    let preferences = Preferences()
    let engine: any SpeechEngine
    private let media = MediaControls()
    private(set) var book: Book?
    private(set) var sentences: [String] = []
    private(set) var playing = false
    private(set) var deadline: Date?
    private(set) var exportProgress: Double?
    var narration: Narration?
    var errorMessage: String?

    private var paused = false
    private var interrupted = false
    private var sleepTask: Task<Void, Never>?
    private var optionsTask: Task<Void, Never>?
    private var exportTask: Task<Void, Never>?
    private var audioActive = false

    init(engine: any SpeechEngine) {
        self.engine = engine
        media.connect { [weak self] action in
            guard let self else { return }
            switch action {
            case .play: self.play()
            case .pause: self.pause()
            case .toggle: self.toggle()
            case .forward: self.skip(1)
            case .backward: self.skip(-1)
            case .interrupted:
                let resume = self.playing
                self.pause()
                self.interrupted = resume
            case .ended(let resume):
                if resume && self.interrupted { self.play() }
                self.interrupted = false
            }
        }
    }

    var index: Int { min(book?.position ?? 0, max(0, sentences.count - 1)) }

    func select(_ next: Book) {
        guard book?.id != next.id else { return }
        clear()
        book = next
        sentences = next.transcript.split(separator: "\n").map(String.init)
    }

    func clear() {
        optionsTask?.cancel()
        engine.stop()
        paused = false
        playing = false
        interrupted = false
        setTimer(minutes: nil)
        deactivate()
        media.clear()
        book = nil
        sentences = []
    }

    func toggle() {
        if playing { pause() } else { play() }
    }

    func play() {
        guard let book, !playing, !sentences.isEmpty, exportProgress == nil else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio)
            try session.setActive(true)
            audioActive = true
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        if book.position >= sentences.count { book.position = 0 }
        playing = true
        interrupted = false
        if paused && engine.resume() {
            paused = false
            update()
        } else {
            speakCurrent()
        }
    }

    func pause() {
        interrupted = false
        guard playing else { return }
        playing = false
        paused = engine.pause()
        if !paused { engine.stop() }
        update()
        deactivate()
    }

    private func deactivate() {
        guard audioActive else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        audioActive = false
    }

    func skip(_ amount: Int) {
        jump(to: index + amount, autoplay: playing)
    }

    func jump(to position: Int, autoplay: Bool = true) {
        guard let book, sentences.indices.contains(position), exportProgress == nil else { return }
        engine.stop()
        paused = false
        book.position = position
        if playing { speakCurrent() }
        else if autoplay { play() }
        else { update() }
    }

    func applyOptions() {
        optionsTask?.cancel()
        if playing {
            // Avoid restarting the synthesizer for every intermediate slider value.
            optionsTask = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
                self?.speakCurrent()
            }
        } else if paused {
            engine.stop()
            paused = false
        }
    }

    private func speakCurrent() {
        guard let book, playing, sentences.indices.contains(book.position) else { return }
        paused = false
        update()
        engine.speak(sentences[book.position], options: preferences.options) { [weak self] in
            guard let self, self.playing, let book = self.book else { return }
            book.position += 1
            if book.position < self.sentences.count {
                self.speakCurrent()
            } else {
                self.playing = false
                self.setTimer(minutes: nil)
                self.update()
                self.deactivate()
            }
        }
    }

    private func update() {
        guard let book else { return }
        book.lastListened = Date()
        do { try book.modelContext?.save() }
        catch { errorMessage = "Could not save your position. \(error.localizedDescription)" }
        media.publish(book, playing: playing)
    }

    func setTimer(minutes: Int?) {
        sleepTask?.cancel()
        deadline = nil
        guard let minutes else { return }
        let seconds = minutes * 60
        deadline = Date().addingTimeInterval(Double(seconds))
        sleepTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            self?.pause()
            self?.deadline = nil
        }
    }

    func export() {
        guard exportProgress == nil, !sentences.isEmpty else { return }
        pause()
        engine.stop()
        paused = false
        exportProgress = 0
        let content = sentences
        let options = preferences.options
        exportTask = Task {
            defer {
                exportProgress = nil
                exportTask = nil
            }
            do {
                let url = try await engine.export(content, options: options) { [weak self] fraction in
                    self?.exportProgress = fraction
                }
                narration = Narration(url: url)
            } catch {
                if !Task.isCancelled { errorMessage = error.localizedDescription }
            }
        }
    }

    func cancelExport() { exportTask?.cancel() }
}
