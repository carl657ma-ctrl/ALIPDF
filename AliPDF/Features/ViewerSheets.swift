import PDFKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct TextEntrySheet: View {
    let title: LocalizedStringKey
    let placeholder: LocalizedStringKey
    let onSave: (String) -> Void
    @State private var text = ""
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                TextField(placeholder, text: $text, axis: .vertical)
                    .focused($focused)
                    .lineLimit(3...6)
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        onSave(text)
                        dismiss()
                    }
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { focused = true }
        }
        .presentationDetents([.medium])
    }
}

struct GoToPageSheet: View {
    let session: DocumentSession
    @State private var text = ""
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                LabeledContent("Pages", value: "\(session.pageCount)")
                TextField("Page number", text: $text)
                    .keyboardType(.numberPad)
                    .focused($focused)
            }
            .navigationTitle("Go to Page")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Go") {
                        if let number = Int(text) {
                            session.goTo(pageIndex: min(max(number, 1), session.pageCount) - 1)
                        }
                        dismiss()
                    }
                    .disabled(Int(text) == nil)
                }
            }
            .onAppear { focused = true }
        }
        .presentationDetents([.medium])
    }
}

struct DocumentInfoSheet: View {
    let session: DocumentSession
    @State private var title = ""
    @State private var author = ""
    @State private var sizeBytes = 0
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Document") {
                    LabeledContent("Pages", value: "\(session.pageCount)")
                    LabeledContent("Size", value: formattedBytes(sizeBytes))
                    LabeledContent("Encrypted", value: session.document.isEncrypted
                                   ? String(localized: "Yes") : String(localized: "No"))
                    if let url = session.url {
                        LabeledContent("File", value: url.lastPathComponent)
                    }
                }
                Section("Metadata") {
                    TextField("Title", text: $title)
                    TextField("Author", text: $author)
                    Button("Save Metadata") {
                        session.pushUndoSnapshot()
                        PDFEngine.setMetadata(document: session.document, title: title, author: author)
                        session.markDirty()
                        dismiss()
                    }
                }
            }
            .navigationTitle("Document Info")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                let meta = PDFEngine.metadata(document: session.document)
                title = meta.title
                author = meta.author
                sizeBytes = session.document.dataRepresentation()?.count ?? 0
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct CompressSheet: View {
    let session: DocumentSession
    @State private var preset = 1
    @State private var compressed: Data?
    @State private var working = false
    @State private var exporting = false
    @State private var originalSize = 0
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Quality") {
                    Picker("Quality", selection: $preset) {
                        Text("High (200 dpi)").tag(0)
                        Text("Balanced (150 dpi)").tag(1)
                        Text("Small (110 dpi)").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: preset) { _, _ in compressed = nil }
                }
                Section {
                    LabeledContent("Original", value: formattedBytes(originalSize))
                    if let compressed {
                        LabeledContent("Compressed", value: formattedBytes(compressed.count))
                        if compressed.count >= originalSize {
                            Text("This PDF is already small — compression would not help. It is mostly text, which compresses well already.")
                                .font(.footnote)
                                .foregroundStyle(.orange)
                        }
                    }
                    Button(working ? "Compressing…" : "Compress") { run() }
                        .disabled(working)
                    if failed {
                        Text("Compression failed for this document.")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                    if let compressed, compressed.count < originalSize {
                        Button("Save Compressed Copy") { exporting = true }
                    }
                } footer: {
                    Text("Compression re-renders pages as images, best for scanned or photo-heavy PDFs. Text in the compressed copy becomes part of the image and is no longer selectable — your original stays untouched.")
                }
            }
            .navigationTitle("Compress PDF")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .fileExporter(isPresented: $exporting,
                          document: ExportDocument(data: compressed ?? Data()),
                          contentType: .pdf,
                          defaultFilename: "\(session.title)-compressed") { result in
                if case .failure = result { failed = true }
            }
            .onAppear {
                if originalSize == 0 {
                    originalSize = session.document.dataRepresentation()?.count ?? 0
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func run() {
        working = true
        let document = session.document
        let (dpi, quality): (CGFloat, CGFloat) = preset == 0 ? (200, 0.8) : preset == 1 ? (150, 0.65) : (110, 0.5)
        Task { @MainActor in
            let data = PDFEngine.compressedData(document: document, dpi: dpi, quality: quality)
            if let check = PDFDocument(data: data), check.pageCount == document.pageCount {
                compressed = data
                failed = false
            } else {
                compressed = nil
                failed = true
            }
            working = false
        }
    }
}

struct ProtectSheet: View {
    let session: DocumentSession
    @State private var password = ""
    @State private var confirm = ""
    @State private var protected: Data?
    @State private var exporting = false
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Password", text: $password)
                    SecureField("Confirm password", text: $confirm)
                    if !password.isEmpty && password != confirm {
                        Text("Passwords do not match.")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                } footer: {
                    Text("Creates an encrypted copy. Anyone opening it must enter this password. Keep it safe — it cannot be recovered.")
                }
                Section {
                    Button("Protect and Save Copy") {
                        // Verify before offering the copy: it must really
                        // lock, reject a wrong password, accept this one.
                        if let data = PDFEngine.protectedData(document: session.document, password: password),
                           let check = PDFDocument(data: data), check.isLocked,
                           !check.unlock(withPassword: password + "x"),
                           check.unlock(withPassword: password) {
                            protected = data
                            failed = false
                            exporting = true
                        } else {
                            failed = true
                        }
                    }
                    .disabled(password.isEmpty || password != confirm)
                    if failed {
                        Text("This document could not be protected. Try a shorter password with Latin letters and numbers.")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Protect with Password")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .fileExporter(isPresented: $exporting,
                          document: ExportDocument(data: protected ?? Data()),
                          contentType: .pdf,
                          defaultFilename: "\(session.title)-protected") { result in
                if case .failure = result { failed = true }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct OCRSheet: View {
    let session: DocumentSession
    @State private var text: String?
    @State private var copied = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let text {
                    ScrollView {
                        Text(text.isEmpty ? String(localized: "No text was recognized on this page.") : text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                            .padding(20)
                    }
                } else {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Recognizing text…")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle("OCR — Page \(session.currentPageNumber)")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(copied ? "Copied" : "Copy") {
                        UIPasteboard.general.string = text ?? ""
                        copied = true
                    }
                    .disabled(text == nil || text?.isEmpty == true)
                }
            }
            .task {
                if let page = session.document.page(at: session.currentPageNumber - 1) {
                    text = await PDFEngine.ocrText(page: page)
                } else {
                    text = ""
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
