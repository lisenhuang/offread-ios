import SwiftData
import SwiftUI

@main
@MainActor
struct OffReadApp: App {
    @State private var player = Player(engine: SystemSpeechEngine())

    @State private var inbox = InboxImporter()

    // Adding an App Group must not redirect SwiftData away from the existing private store.
    private let library = Result {
        try ModelContainer(for: Book.self, configurations: ModelConfiguration(groupContainer: .none))
    }

    var body: some Scene {
        WindowGroup {
            switch library {
            case .success(let container):
                LibraryView()
                    .modelContainer(container)
                    .environment(player)
                    .environment(inbox)
                    .onChange(of: player.preferences.options) { player.applyOptions() }
            case .failure(let error):
                ContentUnavailableView("Could not open the library", systemImage: "books.vertical",
                                       description: Text(error.localizedDescription))
            }
        }
    }
}
