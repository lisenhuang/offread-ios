import Foundation
import Observation
import SwiftData

@MainActor @Observable
final class InboxImporter {
    struct Failure: Identifiable {
        let id: URL
        let message: String

        var title: String {
            switch id.pathExtension {
            case "link", "json": "Web article"
            case "snippet": "Shared text"
            default: id.lastPathComponent
            }
        }
    }

    private(set) var failures: [Failure] = []
    private var draining = false
    private var rescan = false

    // One importer serves all windows. A foreground event during a download needs a fresh scan.
    func drain(_ inbox: ShareInbox, into context: ModelContext,
               load: @Sendable (URL) async throws -> Reading = DocumentImporter.shared) async throws {
        guard !draining else {
            rescan = true
            return
        }
        draining = true
        defer { draining = false }
        repeat {
            rescan = false
            failures = []
            for item in try inbox.items() {
                try Task.checkCancellation()
                do {
                    let reading = try await load(item)
                    try Task.checkCancellation()
                    _ = try Book.insert(reading, into: context, skipDuplicate: true)
                    try ShareInbox.remove(item)
                } catch {
                    try Task.checkCancellation()
                    failures.append(Failure(id: item, message: error.localizedDescription))
                }
            }
        } while rescan
    }

    func discard(_ failure: Failure) throws {
        try ShareInbox.remove(failure.id)
        failures.removeAll { $0.id == failure.id }
    }
}
