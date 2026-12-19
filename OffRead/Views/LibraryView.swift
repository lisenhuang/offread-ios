import SwiftData
import SwiftUI
import VisionKit

struct LibraryView: View {
    private enum Sheet: String, Identifiable {
        case paste, web, scan, settings
        var id: String { rawValue }
    }

    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(InboxImporter.self) private var inbox
    @Environment(Player.self) private var player
    @Query(sort: \Book.added, order: .reverse) private var books: [Book]
    @AppStorage("sampleInstalled") private var sampleInstalled = false
    @State private var search = ""
    @State private var path: [UUID] = []
    @State private var sheet: Sheet?
    @State private var picking = false
    @State private var importing = false

    private var filtered: [Book] {
        books.filter {
            search.isEmpty || $0.title.localizedCaseInsensitiveContains(search)
                || $0.source.localizedCaseInsensitiveContains(search)
        }.sorted { ($0.lastListened ?? $0.added) > ($1.lastListened ?? $1.added) }
    }

    var body: some View {
        @Bindable var player = player
        NavigationStack(path: $path) {
            List {
                pendingShares
                ForEach(filtered) { book in
                    NavigationLink(value: book.id) { BookRow(book: book) }
                        .swipeActions {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                delete(book)
                            }
                        }
                }
            }
            .listStyle(.plain)
            .overlay {
                if books.isEmpty && inbox.failures.isEmpty {
                    ContentUnavailableView {
                        Label("Your library is empty", systemImage: "books.vertical")
                    } description: {
                        Text("Add a document to listen offline.")
                    } actions: {
                        addMenu
                    }
                } else if filtered.isEmpty && inbox.failures.isEmpty {
                    ContentUnavailableView.search(text: search)
                }
            }
            .searchable(text: $search, prompt: "Titles and sources")
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Settings", systemImage: "gearshape") { sheet = .settings }
                }
                ToolbarItem(placement: .topBarTrailing) { addMenu }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let book = player.book {
                    HStack(spacing: 16) {
                        Button {
                            path = [book.id]
                        } label: {
                            HStack {
                                Image(systemName: "waveform").font(.title2)
                                Text(book.title).font(.headline).lineLimit(1)
                                Spacer()
                            }
                        }
                        Button(player.playing ? "Pause" : "Play",
                               systemImage: player.playing ? "pause.fill" : "play.fill") {
                            player.toggle()
                        }
                        .labelStyle(.iconOnly)
                        .font(.title2)
                    }
                    .padding().background(.regularMaterial)
                }
            }
            .navigationDestination(for: UUID.self) { id in
                if let book = books.first(where: { $0.id == id }) {
                    ReaderView(book: book).id(book.id)
                }
            }
        }
        .sheet(item: $sheet) { item in
            switch item {
            case .settings: SettingsView()
            case .web:
                ImportForm(web: true) { _, value in
                    start { try await DocumentImporter.article(value) }
                }
            case .paste:
                ImportForm(web: false) { title, value in
                    start { try Reading(title: title, source: "Pasted text", text: value) }
                }
            case .scan:
                ScannerView { result in
                    sheet = nil
                    switch result {
                    case .success(let pages):
                        if !pages.isEmpty { start { try DocumentImporter.scan(pages) } }
                    case .failure(let error): player.errorMessage = error.localizedDescription
                    }
                }
                .ignoresSafeArea()
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: DocumentImporter.types) { result in
            switch result {
            case .success(let url): open(url)
            case .failure(let error): player.errorMessage = error.localizedDescription
            }
        }
        .onOpenURL { url in
            sheet = nil
            open(url)
        }
        .task {
            guard !sampleInstalled else { return }
            do {
                if try context.fetchCount(FetchDescriptor<Book>()) == 0 {
                    try insert(DocumentImporter.sample(), navigate: false)
                }
                sampleInstalled = true
            } catch { player.errorMessage = error.localizedDescription }
        }
        .onChange(of: scenePhase, initial: true) {
            guard scenePhase == .active else { return }
            Task {
                do { try await inbox.drain(ShareInbox.shared(), into: context) }
                catch { player.errorMessage = error.localizedDescription }
            }
        }
        .disabled(importing || player.exportProgress != nil)
        .overlay {
            if importing {
                ProgressView("Importing…")
                    .padding(28).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
            } else if let progress = player.exportProgress {
                VStack(spacing: 16) {
                    ProgressView("Creating narration", value: progress)
                    Button("Cancel", role: .cancel) { player.cancelExport() }
                }
                .frame(maxWidth: 270).padding(24)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
            }
        }
        .sheet(item: $player.narration) { narration in
            ShareView(url: narration.url)
        }
        .alert("OffRead", isPresented: Binding(
            get: { player.errorMessage != nil }, set: { if !$0 { player.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { player.errorMessage = nil }
        } message: {
            Text(player.errorMessage ?? "")
        }
    }

    @ViewBuilder private var pendingShares: some View {
        if !inbox.failures.isEmpty {
            Section("Pending shares") {
                ForEach(inbox.failures) { failure in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(failure.title).font(.headline)
                        Text(failure.message).font(.caption)
                        Text("OffRead will retry when you return.").font(.caption).foregroundStyle(.secondary)
                    }
                    .swipeActions {
                        Button("Discard", role: .destructive) {
                            do { try inbox.discard(failure) }
                            catch { player.errorMessage = error.localizedDescription }
                        }
                    }
                }
            }
        }
    }

    private var addMenu: some View {
        Menu {
            Button("Choose file", systemImage: "folder") { picking = true }
            Button("Paste text", systemImage: "doc.on.clipboard") { sheet = .paste }
            Button("Web article", systemImage: "globe") { sheet = .web }
            Button("Scan pages", systemImage: "doc.viewfinder") { sheet = .scan }
                .disabled(!VNDocumentCameraViewController.isSupported)
        } label: {
            Label("Add document", systemImage: "plus.circle.fill")
        }
    }

    private func open(_ url: URL) {
        start { try DocumentImporter.file(url) }
    }

    private func start(_ load: @escaping @Sendable () async throws -> Reading) {
        guard !importing else {
            player.errorMessage = "An import is already in progress. Try again when it finishes."
            return
        }
        importing = true
        Task {
            defer { importing = false }
            do {
                let reading = try await Task.detached(priority: .userInitiated, operation: load).value
                try insert(reading, navigate: true)
            } catch { player.errorMessage = error.localizedDescription }
        }
    }

    private func insert(_ reading: Reading, navigate: Bool) throws {
        let book = try Book.insert(reading, into: context)
        if navigate {
            search = ""
            path = [book.id]
        }
    }

    private func delete(_ book: Book) {
        if book.id == player.book?.id { player.clear() }
        context.delete(book)
        do { try context.save() }
        catch {
            context.rollback()
            player.errorMessage = error.localizedDescription
        }
    }
}

private struct BookRow: View {
    let book: Book

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: book.progress == 1 ? "checkmark.seal.fill" : "book.closed.fill")
                .font(.title2).foregroundStyle(.tint)
                .frame(width: 52, height: 68)
                .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 5) {
                Text(book.title).font(.system(.headline, design: .serif)).lineLimit(2)
                HStack {
                    Text(book.source).lineLimit(1)
                    if let date = book.lastListened {
                        Text("·")
                        Text(date.formatted(.relative(presentation: .named)))
                    }
                }
                .font(.caption).foregroundStyle(.secondary)
                HStack {
                    ProgressView(value: book.progress)
                    Text(book.progress, format: .percent.precision(.fractionLength(0)))
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 7)
        .accessibilityElement(children: .combine)
    }
}
