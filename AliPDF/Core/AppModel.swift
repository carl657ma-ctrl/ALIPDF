import Foundation
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Export document (single fileExporter seam)

struct ExportDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.pdf, .png, .jpeg, .plainText, .data]
    static let writableContentTypes: [UTType] = [.pdf, .png, .jpeg, .plainText, .data]
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

// MARK: - Recents

struct RecentItem: Codable, Identifiable, Equatable {
    var id: UUID
    var title: String
    var bookmark: Data
    var date: Date
    var pageCount: Int
    var thumbnail: Data?
}

@MainActor
@Observable
final class RecentsStore {
    private(set) var items: [RecentItem] = []
    private let key = "alipdf.recents.v1"

    init() { load() }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([RecentItem].self, from: data) else { return }
        items = decoded
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    func add(url: URL, document: PDFDocument) {
        guard let bookmark = try? url.bookmarkData(options: .minimalBookmark,
                                                   includingResourceValuesForKeys: nil,
                                                   relativeTo: nil) else { return }
        var thumbnail: Data?
        if let page = document.page(at: 0) {
            thumbnail = page.thumbnail(of: CGSize(width: 160, height: 220), for: .cropBox)
                .jpegData(compressionQuality: 0.7)
        }
        let item = RecentItem(id: UUID(), title: url.deletingPathExtension().lastPathComponent,
                              bookmark: bookmark, date: Date(),
                              pageCount: document.pageCount, thumbnail: thumbnail)
        // Same file re-opened replaces its entry; a different file that
        // merely shares the name must not evict it.
        items.removeAll { existing in
            guard let existingURL = resolve(existing) else { return false }
            return existingURL.standardizedFileURL.path == url.standardizedFileURL.path
        }
        items.insert(item, at: 0)
        items = Array(items.prefix(40))
        persist()
    }

    func remove(_ item: RecentItem) {
        items.removeAll { $0.id == item.id }
        persist()
    }

    func clear() {
        items = []
        persist()
    }

    func resolve(_ item: RecentItem) -> URL? {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: item.bookmark,
                                 options: [],
                                 relativeTo: nil,
                                 bookmarkDataIsStale: &stale),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        if stale, let refreshed = try? url.bookmarkData(options: .minimalBookmark,
                                                        includingResourceValuesForKeys: nil,
                                                        relativeTo: nil),
           let index = items.firstIndex(where: { $0.id == item.id }) {
            items[index].bookmark = refreshed
            persist()
        }
        return url
    }
}

// MARK: - Document session

@MainActor
@Observable
final class DocumentSession {
    private(set) var document: PDFDocument
    var url: URL?
    var title: String
    var isDirty = false
    /// Bumped after every mutation so the PDFView refreshes deterministically.
    var version = 0
    var currentPageNumber = 1
    var needsPassword: Bool
    @ObservationIgnored weak var pdfView: PDFView?
    @ObservationIgnored nonisolated(unsafe) private var scopedURL: URL?
    @ObservationIgnored private var undoStack: [Data] = []
    @ObservationIgnored private var formBaseline: [String: String] = [:]
    @ObservationIgnored private var formBaselineData: Data?

    init(document: PDFDocument, url: URL?, title: String) {
        self.document = document
        self.url = url
        self.title = title
        self.needsPassword = document.isLocked
        if let url, url.startAccessingSecurityScopedResource() {
            scopedURL = url
        }
        captureFormBaseline()
    }

    private func currentFormValues() -> [String: String] {
        var values: [String: String] = [:]
        for pageIndex in 0..<document.pageCount {
            guard let page = document.page(at: pageIndex) else { continue }
            for annotation in page.annotations
            where annotation.type == PDFAnnotationSubtype.widget.rawValue {
                let key = "\(pageIndex):\(annotation.fieldName ?? "")"
                values[key] = annotation.widgetStringValue ?? ""
            }
        }
        return values
    }

    func captureFormBaseline() {
        formBaseline = needsPassword ? [:] : currentFormValues()
        formBaselineData = formBaseline.isEmpty ? nil : document.dataRepresentation()
    }

    /// PDFKit widget edits bypass our mutation paths; detect them so
    /// dirty state, close prompt and undo stay truthful.
    func refreshFormEditState() {
        guard !formBaseline.isEmpty, currentFormValues() != formBaseline else { return }
        if !isDirty, let formBaselineData {
            undoStack.append(formBaselineData)
        }
        isDirty = true
    }

    deinit {
        scopedURL?.stopAccessingSecurityScopedResource()
    }

    var pageCount: Int { document.pageCount }
    var canUndo: Bool { !undoStack.isEmpty }

    func unlock(password: String) -> Bool {
        let ok = document.unlock(withPassword: password)
        if ok {
            needsPassword = false
            captureFormBaseline()
            version += 1
        }
        return ok
    }

    /// Call BEFORE mutating the document. Snapshot-based real undo.
    func pushUndoSnapshot() {
        guard let data = document.dataRepresentation(), data.count < 40_000_000 else { return }
        undoStack.append(data)
        while undoStack.count > 20 || undoStack.reduce(0, { $0 + $1.count }) > 80_000_000 {
            undoStack.removeFirst()
        }
    }

    func markDirty() {
        isDirty = true
        clampCurrentPage()
        version += 1
    }

    func clampCurrentPage() {
        currentPageNumber = min(max(currentPageNumber, 1), max(document.pageCount, 1))
    }

    @discardableResult
    func performUndo() -> Bool {
        guard let data = undoStack.popLast(),
              let restored = PDFDocument(data: data) else { return false }
        document = restored
        isDirty = true
        needsPassword = restored.isLocked
        clampCurrentPage()
        version += 1
        return true
    }

    /// Saves back in place when the file is writable. Returns true on success.
    @discardableResult
    func saveInPlace() -> Bool {
        guard let url, !needsPassword else { return false }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        refreshFormEditState()
        if document.write(to: url) {
            isDirty = false
            captureFormBaseline()
            return true
        }
        if let data = document.dataRepresentation(),
           (try? data.write(to: url, options: .atomic)) != nil {
            isDirty = false
            captureFormBaseline()
            return true
        }
        return false
    }

    func goTo(pageIndex: Int) {
        guard document.pageCount > 0 else { return }
        let clamped = min(max(pageIndex, 0), document.pageCount - 1)
        guard let page = document.page(at: clamped) else { return }
        pdfView?.go(to: page)
        currentPageNumber = clamped + 1
    }

    func goTo(selection: PDFSelection) {
        pdfView?.setCurrentSelection(selection, animate: true)
        pdfView?.go(to: selection)
    }
}

// MARK: - App model

@MainActor
@Observable
final class AppModel {
    var session: DocumentSession?
    var errorMessage: String?
    let recents = RecentsStore()

    func open(url: URL) {
        if let session, session.isDirty {
            errorMessage = String(localized: "Save or close the current document first — it has unsaved changes.")
            return
        }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        guard let document = PDFDocument(url: url) else {
            errorMessage = String(localized: "This file could not be opened as a PDF.")
            return
        }
        let title = url.deletingPathExtension().lastPathComponent
        session = DocumentSession(document: document, url: url, title: title)
        if !document.isLocked {
            recents.add(url: url, document: document)
        }
    }

    func open(document: PDFDocument, title: String, created: Bool = false) {
        let newSession = DocumentSession(document: document, url: nil, title: title)
        // A brand-new document exists only in memory: closing must prompt.
        if created { newSession.isDirty = true }
        session = newSession
    }

    func openSample() {
        if let url = Bundle.main.url(forResource: "Sample", withExtension: "pdf"),
           let document = PDFDocument(url: url) {
            session = DocumentSession(document: document, url: nil, title: "AliPDF Sample")
        } else {
            open(document: PDFEngine.sampleDocument(), title: "AliPDF Sample")
        }
    }

    func closeSession() {
        session = nil
    }
}
