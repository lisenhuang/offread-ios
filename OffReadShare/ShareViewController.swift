import SwiftUI
import UIKit

@MainActor
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        guard let context = extensionContext else { return }
        let host = UIHostingController(rootView: ShareSheet(context: context))
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
        preferredContentSize = CGSize(width: 400, height: 300)
    }
}

@MainActor
private struct ShareSheet: View {
    let context: NSExtensionContext
    @State private var task: Task<Void, Never>?
    @State private var status = "Save to your library for offline listening."
    @State private var done = false

    var body: some View {
        VStack(spacing: 18) {
            if done {
                Image(systemName: "checkmark.circle.fill")
                    .font(.largeTitle).foregroundStyle(.green).accessibilityHidden(true)
            } else if task != nil {
                ProgressView()
            } else {
                Label("OffRead", systemImage: "books.vertical").font(.title2.bold())
            }
            Text(status).multilineTextAlignment(.center)
            HStack(spacing: 24) {
                if done {
                    Button("Done") { context.completeRequest(returningItems: [], completionHandler: nil) }
                        .buttonStyle(.borderedProminent)
                } else {
                    Button("Cancel", role: .cancel) {
                        task?.cancel()
                        context.cancelRequest(withError: CocoaError(.userCancelled))
                    }
                    Button("Save") {
                        guard task == nil else { return }
                        task = Task { await save() }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(task != nil)
                }
            }
        }
        .padding()
        .onDisappear { task?.cancel() }
    }

    private func save() async {
        defer { task = nil }
        do {
            let inbox = try ShareInbox.shared()
            let folder = try inbox.stage()
            defer { try? FileManager.default.removeItem(at: folder) }
            var count = 0
            var deferred = false
            for case let item as NSExtensionItem in context.inputItems {
                let inputs = (item.attachments ?? []).compactMap { ShareInput($0) }
                // Some hosts supply a caption alongside the web URL.
                let hasLink = inputs.contains { $0.isLink }
                for input in inputs where !(hasLink && input.isText) {
                    try Task.checkCancellation()
                    status = "Saving to OffRead…"
                    if let link = try await input.stage(in: folder) {
                        try Task.checkCancellation()
                        status = "Downloading article…"
                        let saved = try await ShareInbox.saveLink(link, in: folder)
                        if !saved { deferred = true }
                    }
                    count += 1
                }
            }
            guard count > 0 else { throw InboxError.unsupported }
            try Task.checkCancellation()
            try inbox.publish(folder)
            status = deferred
                ? "Link saved. Open OffRead while online to finish downloading."
                : "Saved. Open OffRead to finish importing."
            done = true
        } catch {
            if !Task.isCancelled { status = error.localizedDescription }
        }
    }
}
