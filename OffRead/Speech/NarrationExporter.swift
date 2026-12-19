import AVFoundation
import Foundation

@MainActor
final class NarrationExporter {
    private let synth = AVSpeechSynthesizer()
    private let sink = AudioSink()

    func render(_ sentences: [String], options: SpeechOptions,
                progress: @escaping @MainActor (Double) -> Void) async throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("OffRead-\(UUID().uuidString).caf")
        do {
            try await withTaskCancellationHandler {
                for (index, sentence) in sentences.enumerated() {
                    try Task.checkCancellation()
                    let utterance = SystemSpeechEngine.utterance(sentence, options: options)
                    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                        let callback = sink.begin(continuation, index: index, url: url)
                        synth.write(utterance, toBufferCallback: callback)
                    }
                    progress(Double(index + 1) / Double(sentences.count))
                }
                try Task.checkCancellation()
                try sink.close()
            } onCancel: {
                Task { @MainActor in
                    self.synth.stopSpeaking(at: .immediate)
                    self.sink.cancel()
                }
            }
            return url
        } catch {
            synth.stopSpeaking(at: .immediate)
            sink.cancel()
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }
}

// The synthesizer owns each buffer only for the duration of its callback.
// All access to the file and the single pending continuation is protected by lock.
private final class AudioSink: @unchecked Sendable {
    private let lock = NSLock()
    private var file: AVAudioFile?
    private var pending: CheckedContinuation<Void, Error>?
    private var activeIndex = -1

    func begin(_ continuation: CheckedContinuation<Void, Error>,
               index: Int, url: URL) -> @Sendable (AVAudioBuffer) -> Void {
        lock.withLock {
            pending = continuation
            activeIndex = index
        }
        return { [self] buffer in
            lock.withLock {
                guard index == activeIndex, let pending else { return }
                do {
                    guard let pcm = buffer as? AVAudioPCMBuffer else { throw AudioError.invalid }
                    // Some system voices send a one-frame end marker.
                    if pcm.frameLength <= 1 {
                        self.pending = nil
                        pending.resume()
                        return
                    }
                    if file == nil {
                        file = try AVAudioFile(forWriting: url, settings: pcm.format.settings,
                                               commonFormat: pcm.format.commonFormat,
                                               interleaved: pcm.format.isInterleaved)
                    }
                    guard let file, file.processingFormat.isEqual(pcm.format) else {
                        throw AudioError.invalid
                    }
                    try file.write(from: pcm)
                } catch {
                    self.pending = nil
                    pending.resume(throwing: error)
                }
            }
        }
    }

    func close() throws {
        try lock.withLock {
            guard file != nil else { throw AudioError.invalid }
            file = nil
        }
    }

    func cancel() {
        lock.withLock {
            file = nil
            pending?.resume(throwing: CancellationError())
            pending = nil
        }
    }

    private enum AudioError: LocalizedError {
        case invalid
        var errorDescription: String? {
            "This voice could not produce a consistent audio file. Try another installed voice."
        }
    }
}
