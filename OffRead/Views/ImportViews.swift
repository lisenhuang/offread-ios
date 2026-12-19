import SwiftUI
import VisionKit

struct ImportForm: View {
    let web: Bool
    let submit: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var value = ""

    var body: some View {
        NavigationStack {
            Form {
                if web {
                    Section {
                        TextField("https://example.com/article", text: $value)
                            .keyboardType(.URL)
                            .textContentType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    } footer: {
                        Text("Connect once to save the article for offline listening. Pages that require a sign-in or scripts may need to be pasted.")
                    }
                } else {
                    TextField("Title (optional)", text: $title)
                    Section("Text to read") {
                        TextEditor(text: $value).frame(minHeight: 260)
                    }
                }
            }
            .navigationTitle(web ? "Web article" : "Paste text")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import") {
                        dismiss()
                        submit(title, value)
                    }
                    .disabled(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

struct ScannerView: UIViewControllerRepresentable {
    let finish: @MainActor (Result<[Data], Error>) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let scanner = VNDocumentCameraViewController()
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, @preconcurrency VNDocumentCameraViewControllerDelegate {
        let finish: @MainActor (Result<[Data], Error>) -> Void

        init(finish: @escaping @MainActor (Result<[Data], Error>) -> Void) {
            self.finish = finish
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController,
                                          didFinishWith scan: VNDocumentCameraScan) {
            var pages: [Data] = []
            for index in 0..<scan.pageCount {
                guard let data = autoreleasepool(invoking: {
                    scan.imageOfPage(at: index).jpegData(compressionQuality: 0.94)
                }) else {
                    finish(.failure(ImportError.empty))
                    return
                }
                pages.append(data)
            }
            finish(.success(pages))
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            finish(.success([]))
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController,
                                          didFailWithError error: Error) {
            finish(.failure(error))
        }
    }
}

struct ShareView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        let file = url
        controller.completionWithItemsHandler = { _, _, _, _ in
            try? FileManager.default.removeItem(at: file)
        }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
