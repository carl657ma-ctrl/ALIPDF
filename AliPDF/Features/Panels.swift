import PDFKit
import SwiftUI
import UniformTypeIdentifiers

enum ToolKind {
    case save, saveCopy, share, print, compress, protect, removePassword
    case exportImages, exportText, ocr, info
}

@MainActor
private final class ThumbnailCache {
    static let shared = ThumbnailCache()
    private var cache: [String: UIImage] = [:]
    private var order: [String] = []

    func image(session: DocumentSession, index: Int, width: CGFloat) -> UIImage? {
        let key = "\(ObjectIdentifier(session.document)):\(session.version):\(index):\(Int(width))"
        if let cached = cache[key] { return cached }
        guard let page = session.document.page(at: index) else { return nil }
        let bounds = page.bounds(for: .cropBox)
        let height = width * bounds.height / max(bounds.width, 1)
        let image = page.thumbnail(of: CGSize(width: width * 2, height: height * 2), for: .cropBox)
        cache[key] = image
        order.append(key)
        if order.count > 120 {
            cache.removeValue(forKey: order.removeFirst())
        }
        return image
    }
}

@MainActor
func pageThumbnail(_ session: DocumentSession, index: Int, width: CGFloat = 160) -> Image? {
    ThumbnailCache.shared.image(session: session, index: index, width: width).map { Image(uiImage: $0) }
}

// MARK: - Search

struct SearchPanel: View {
    let session: DocumentSession
    @State private var query = ""
    @State private var results: [PDFSelection] = []
    @State private var searched = false
    @State private var currentResult = 0
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if searched && !results.isEmpty {
                    Text("\(results.count) results")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                if searched && results.isEmpty {
                    ContentUnavailableView("No results", systemImage: "magnifyingglass",
                                           description: Text("Try a different word."))
                }
                ForEach(Array(results.enumerated()), id: \.offset) { index, selection in
                    Button {
                        currentResult = index
                        session.goTo(selection: selection)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(selection.string ?? "")
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                            if let page = selection.pages.first {
                                let pageIndex = session.document.index(for: page)
                                if pageIndex >= 0, pageIndex < session.document.pageCount {
                                    Text("Page \(pageIndex + 1)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Search")
            .searchable(text: $query, prompt: Text("Search in document"))
            .onSubmit(of: .search) { runSearch() }
            .onChange(of: query) { _, _ in runSearch() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Previous", systemImage: "chevron.up") { step(-1) }
                        .disabled(results.isEmpty)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Next", systemImage: "chevron.down") { step(1) }
                        .disabled(results.isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func step(_ delta: Int) {
        guard !results.isEmpty else { return }
        currentResult = (currentResult + delta + results.count) % results.count
        session.goTo(selection: results[currentResult])
    }

    private func runSearch() {
        results = PDFEngine.search(document: session.document, query: query)
        currentResult = 0
        searched = !query.trimmingCharacters(in: .whitespaces).isEmpty
        session.pdfView?.highlightedSelections = results.isEmpty ? nil : results
    }
}

// MARK: - Outline

struct OutlinePanel: View {
    let session: DocumentSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let items = PDFEngine.outlineItems(document: session.document)
        NavigationStack {
            Group {
                if items.isEmpty {
                    ContentUnavailableView("No outline", systemImage: "list.bullet.indent",
                                           description: Text("This PDF has no bookmarks. Use Thumbnails to jump between pages."))
                } else {
                    List(items) { item in
                        Button {
                            if item.pageIndex >= 0 {
                                session.goTo(pageIndex: item.pageIndex)
                                dismiss()
                            }
                        } label: {
                            HStack {
                                Text(item.label)
                                    .foregroundStyle(.primary)
                                    .padding(.leading, CGFloat(item.depth) * 16)
                                Spacer()
                                if item.pageIndex >= 0 {
                                    Text("\(item.pageIndex + 1)")
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Outline")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Thumbnails

struct ThumbnailsPanel: View {
    let session: DocumentSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 14)], spacing: 16) {
                    ForEach(0..<session.pageCount, id: \.self) { index in
                        Button {
                            session.goTo(pageIndex: index)
                            dismiss()
                        } label: {
                            VStack(spacing: 6) {
                                if let image = pageThumbnail(session, index: index) {
                                    image.resizable().scaledToFit()
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8)
                                                .stroke(index + 1 == session.currentPageNumber
                                                        ? Color.accentColor : Color.secondary.opacity(0.3),
                                                        lineWidth: index + 1 == session.currentPageNumber ? 3 : 1))
                                }
                                Text("\(index + 1)")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.primary)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("Page \(index + 1)"))
                    }
                }
                .padding(16)
            }
            .navigationTitle("Pages")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }
}

// MARK: - Annotations list

struct AnnotationsPanel: View {
    let session: DocumentSession
    @State private var refresh = 0
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let items = PDFEngine.annotationItems(document: session.document)
        NavigationStack {
            Group {
                if items.isEmpty {
                    ContentUnavailableView("No annotations", systemImage: "highlighter",
                                           description: Text("Highlights, notes and drawings you add will appear here."))
                } else {
                    List {
                        ForEach(items) { item in
                            Button {
                                session.goTo(pageIndex: item.pageIndex)
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.typeName)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    if !item.contents.isEmpty {
                                        Text(item.contents)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                    }
                                    Text("Page \(item.pageIndex + 1)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .swipeActions {
                                Button("Delete", role: .destructive) {
                                    session.pushUndoSnapshot()
                                    session.document.page(at: item.pageIndex)?
                                        .removeAnnotation(item.annotation)
                                    session.markDirty()
                                    refresh += 1
                                }
                            }
                        }
                    }
                    .id(refresh)
                }
            }
            .navigationTitle("Annotations")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Organize pages

struct OrganizePanel: View {
    let session: DocumentSession
    let onMergeRequest: () -> Void
    let onExport: (Data, String, UTType) -> Void
    @State private var selected: Set<Int> = []
    @State private var refresh = 0
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 14)], spacing: 16) {
                        ForEach(0..<session.pageCount, id: \.self) { index in
                            pageCell(index)
                        }
                    }
                    .padding(16)
                }
                .id(refresh)
                Divider()
                controls
            }
            .navigationTitle("Organize Pages")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }

    private func pageCell(_ index: Int) -> some View {
        Button {
            if selected.contains(index) { selected.remove(index) } else { selected.insert(index) }
        } label: {
            VStack(spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    if let image = pageThumbnail(session, index: index) {
                        image.resizable().scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    Image(systemName: selected.contains(index) ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected.contains(index) ? Color.accentColor : Color.secondary)
                        .background(Circle().fill(Color(.systemBackground)))
                        .padding(4)
                }
                Text("\(index + 1)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Page \(index + 1)"))
        .accessibilityAddTraits(selected.contains(index) ? [.isSelected] : [])
    }

    private var controls: some View {
        VStack(spacing: 10) {
            Text(selected.isEmpty ? "Tap pages to select them" : "\(selected.count) selected")
                .font(.caption)
                .foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    toolButton("Rotate", "rotate.right", enabled: !selected.isEmpty) { rotateSelected() }
                    toolButton("Duplicate", "plus.square.on.square", enabled: !selected.isEmpty) { duplicateSelected() }
                    toolButton("Delete", "trash",
                               enabled: !selected.isEmpty && selected.count < session.pageCount) { deleteSelected() }
                    toolButton("Move Left", "arrow.left", enabled: selected.count == 1) { moveSelected(by: -1) }
                    toolButton("Move Right", "arrow.right", enabled: selected.count == 1) { moveSelected(by: 1) }
                    toolButton("Extract", "doc.on.doc", enabled: !selected.isEmpty) { extractSelected() }
                    toolButton("Blank Page", "doc.badge.plus") { insertBlank() }
                    toolButton("Merge PDF", "doc.on.doc.fill") { onMergeRequest() }
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 12)
        }
        .padding(.top, 10)
    }

    private func toolButton(_ title: LocalizedStringKey, _ icon: String, enabled: Bool = true,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
        .glassPill()
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }

    private func mutate(_ change: () -> Void) {
        session.pushUndoSnapshot()
        change()
        selected = []
        session.markDirty()
        refresh += 1
    }

    private func rotateSelected() {
        let targets = Array(selected)
        mutate {
            for index in targets {
                if let page = session.document.page(at: index) {
                    PDFEngine.rotate(page: page, by: 90)
                }
            }
        }
    }

    private func duplicateSelected() {
        let targets = selected.sorted(by: >)
        guard !targets.isEmpty else { return }
        mutate {
            for index in targets {
                if let page = session.document.page(at: index)?.copy() as? PDFPage {
                    session.document.insert(page, at: index + 1)
                }
            }
        }
    }

    private func deleteSelected() {
        guard !selected.isEmpty, selected.count < session.pageCount else { return }
        mutate {
            for index in selected.sorted(by: >) {
                session.document.removePage(at: index)
            }
        }
    }

    private func moveSelected(by offset: Int) {
        guard selected.count == 1, let index = selected.first else { return }
        let target = index + offset
        guard target >= 0, target < session.pageCount else { return }
        mutate { session.document.exchangePage(at: index, withPageAt: target) }
    }

    private func extractSelected() {
        let indices = Array(selected)
        let extracted = PDFEngine.extract(document: session.document, pageIndices: indices)
        if let data = extracted.dataRepresentation() {
            onExport(data, "\(session.title)-extracted", .pdf)
        }
    }

    private func insertBlank() {
        mutate {
            PDFEngine.insertBlankPage(into: session.document, at: session.currentPageNumber)
        }
    }

}

// MARK: - Tools

struct ToolsPanel: View {
    let session: DocumentSession
    let onTool: (ToolKind) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Document") {
                    row("Save", "square.and.arrow.down", .save)
                    row("Save a Copy", "doc.on.doc", .saveCopy)
                    row("Print", "printer", .print)
                    row("Document Info", "info.circle", .info)
                }
                Section("More tools") {
                    row("Compress PDF", "arrow.down.right.and.arrow.up.left", .compress)
                    row("Protect with Password", "lock.fill", .protect)
                    if session.document.isEncrypted && !session.needsPassword {
                        row("Remove Password", "lock.open.fill", .removePassword)
                    }
                    row("Export Page as Image", "photo", .exportImages)
                    row("Export Text", "text.quote", .exportText)
                    row("OCR This Page", "text.viewfinder", .ocr)
                }
            }
            .navigationTitle("Tools")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ title: LocalizedStringKey, _ icon: String, _ tool: ToolKind) -> some View {
        Button {
            dismiss()
            onTool(tool)
        } label: {
            Label(title, systemImage: icon)
                .foregroundStyle(.primary)
        }
        .accessibilityIdentifier("tool.\(String(describing: tool))")
    }
}
