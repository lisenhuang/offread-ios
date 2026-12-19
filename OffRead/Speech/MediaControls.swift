import AVFoundation
import MediaPlayer

@MainActor
final class MediaControls {
    enum Action: Sendable { case play, pause, toggle, forward, backward, interrupted, ended(Bool) }

    private var commands: [(MPRemoteCommand, Any)] = []
    private var observers: [NSObjectProtocol] = []

    func connect(_ perform: @escaping @MainActor @Sendable (Action) -> Void) {
        guard commands.isEmpty else { return }
        let center = MPRemoteCommandCenter.shared()
        func bind(_ command: MPRemoteCommand, to action: Action) {
            let token = command.addTarget(handler: Self.handler(action, perform))
            commands.append((command, token))
        }
        bind(center.playCommand, to: .play)
        bind(center.pauseCommand, to: .pause)
        bind(center.togglePlayPauseCommand, to: .toggle)
        bind(center.nextTrackCommand, to: .forward)
        bind(center.previousTrackCommand, to: .backward)
        setEnabled(false)
        observers = Self.observeAudio(perform)
    }

    private nonisolated static func handler(
        _ action: Action, _ perform: @escaping @MainActor @Sendable (Action) -> Void
    ) -> @Sendable (MPRemoteCommandEvent) -> MPRemoteCommandHandlerStatus {
        { _ in
            Task { @MainActor in perform(action) }
            return .success
        }
    }

    private nonisolated static func observeAudio(
        _ perform: @escaping @MainActor @Sendable (Action) -> Void
    ) -> [NSObjectProtocol] {
        let center = NotificationCenter.default
        let interruption = center.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: nil
        ) { note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            let flags = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let resume = AVAudioSession.InterruptionOptions(rawValue: flags).contains(.shouldResume)
            Task { @MainActor in perform(type == .began ? .interrupted : .ended(resume)) }
        }
        let route = center.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: nil
        ) { note in
            guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable else { return }
            Task { @MainActor in perform(.pause) }
        }
        return [interruption, route]
    }

    private func setEnabled(_ enabled: Bool) {
        for (command, _) in commands { command.isEnabled = enabled }
    }

    func publish(_ book: Book, playing: Bool) {
        setEnabled(true)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: book.title,
            MPMediaItemPropertyArtist: "OffRead · \(min(book.position + 1, book.sentenceCount)) of \(book.sentenceCount)",
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyPlaybackProgress: book.progress
        ]
    }

    func clear() {
        setEnabled(false)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }
}
