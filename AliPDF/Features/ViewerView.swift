import PDFKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ViewerView: View {
    @Environment(AppModel.self) private var model
    @Bindable var session: DocumentSession
    @AppStorage("alipdf.displayMode") private var displayMode = "continuous"
    @AppStorage("alipdf.darkBackground") private var darkBackground = false

    private enum DockMode { case none, annotate, sign }
    private enum Placement: Equatable {
        case note, text, initials, signature
        case date, check, cross
        case ink
        case shape(PDFEngine.ShapeKind)
    }
    private enum ViewerSheet: Identifiable {
        case search, outline, thumbnails, annotations, organize, tools
        case info, signaturePad, ocr, goToPage, protect, compress
        case textEntry(Placement)
        case share([URL])
        var id: String {
            switch self {
            case .textEntry(let placement): return "text-\(String(describing: placement))"
            case .share: return "share"
            default: return String(describing: self)
            }
        }
    }
    private struct ExportItem {
        var data: Data
        var filename: String
        var type: UTType
    }

    @State private var dockMode: DockMode = .none
    @State private var placement: Placement?
    @State private var sheet: ViewerSheet?
    @State private var exportItem: ExportItem?
    @State private var exportIsSaveCopy = false
    @State private var importingMerge = false
    @State private var message: String?
    @State private var confirmClose = false
    @State private var markupColor: UIColor = .yellow
    @State private var pendingPoint: (pageIndex: Int, point: CGPoint)?
    @State private var dragPoints: [CGPoint] = []
    @State private var unlockPassword = ""
    @State private var unlockFailed = false

    var body: some View {
        ZStack {
            AmbientBackdrop()
            VStack(spacing: 0) {
                topBar
                ZStack {
                    PDFViewRepresentable(session: session, displayMode: displayMode,
                                         darkBackground: darkBackground,
                                         version: session.version)
                    if placement != nil {
                        placementOverlay
                    }
                    if session.needsPassword {
                        unlockOverlay
                    }
                }
                if !session.needsPassword {
                    bottomArea
                }
            }
        }
        // Exactly ONE sheet, ONE importer, ONE exporter on this view.
        .sheet(item: $sheet) { item in sheetContent(item) }
        .fileImporter(isPresented: $importingMerge, allowedContentTypes: [.pdf]) { result in
            handleMerge(result)
        }
        .fileExporter(isPresented: Binding(
            get: { exportItem != nil },
            set: { if !$0 { exportItem = nil } }
        ), document: ExportDocument(data: exportItem?.data ?? Data()),
           contentType: exportItem?.type ?? .pdf,
           defaultFilename: exportItem?.filename ?? session.title) { result in
            switch result {
            case .success(let url):
                message = String(localized: "Saved.")
                if exportIsSaveCopy {
                    session.url = url
                    session.isDirty = false
                    session.captureFormBaseline()
                    model.recents.add(url: url, document: session.document)
                }
            case .failure:
                message = String(localized: "The file could not be saved. Try again or choose another location.")
            }
            exportIsSaveCopy = false
            exportItem = nil
        }
        .alert("AliPDF", isPresented: Binding(
            get: { message != nil },
            set: { if !$0 { message = nil } }
        )) {
            Button("OK", role: .cancel) { message = nil }
        } message: {
            Text(message ?? "")
        }
        .confirmationDialog("Unsaved changes", isPresented: $confirmClose,
                            titleVisibility: .visible) {
            Button("Save") {
                if save() { model.closeSession() }
            }
            Button("Discard Changes", role: .destructive) { model.closeSession() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You have edits that are not saved yet.")
        }
    }

    // MARK: - Top bar

    private var topBar: some View {
        HStack(spacing: 14) {
            Button("Close", systemImage: "chevron.backward") {
                session.refreshFormEditState()
                if session.isDirty { confirmClose = true } else { model.closeSession() }
            }
            .labelStyle(.iconOnly)
            .font(.headline)
            .accessibilityIdentifier("viewer.close")

            VStack(alignment: .leading, spacing: 1) {
                Text(session.title)
                    .font(.headline)
                    .lineLimit(1)
                if session.isDirty {
                    Text("Unsaved changes")
                        .font(.caption2)
                        .foregroundStyle(Color.orange)
                }
            }
            Spacer()
            if session.canUndo && !session.needsPassword {
                Button("Undo", systemImage: "arrow.uturn.backward") {
                    _ = session.performUndo()
                }
                .labelStyle(.iconOnly)
            }
            if !session.needsPassword && placement == nil {
                Button("Search", systemImage: "magnifyingglass") { sheet = .search }
                    .labelStyle(.iconOnly)
                    .accessibilityIdentifier("viewer.search")
                Button("Share", systemImage: "square.and.arrow.up") { shareDocument() }
                    .labelStyle(.iconOnly)
            }
            Menu {
                Button("Outline", systemImage: "list.bullet.indent") { sheet = .outline }
                Button("Pages", systemImage: "square.grid.2x2") { sheet = .thumbnails }
                Button("Annotations", systemImage: "highlighter") { sheet = .annotations }
                Divider()
                Picker("Display", selection: $displayMode) {
                    Text("Continuous scroll").tag("continuous")
                    Text("Single page").tag("single")
                    Text("Horizontal paging").tag("horizontal")
                }
                Toggle("Dark background", isOn: $darkBackground)
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.headline)
            }
            .accessibilityLabel(Text("More"))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: - Bottom dock

    private var bottomArea: some View {
        VStack(spacing: 8) {
            if placement != nil {
                HStack(spacing: 8) {
                    Image(systemName: "hand.tap")
                    Text(placementHint)
                        .font(.caption.weight(.medium))
                    Spacer()
                    Button("Cancel") { placement = nil }
                        .font(.caption.weight(.semibold))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .glassPill(tint: .red)
                .padding(.horizontal, 16)
            } else if dockMode != .none {
                subToolbar
            }

            HStack(spacing: 10) {
                Button {
                    sheet = .goToPage
                } label: {
                    Text("\(session.currentPageNumber) / \(session.pageCount)")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                .glassPill()
                .accessibilityLabel(Text("Page \(session.currentPageNumber) of \(session.pageCount)"))

                GlassEffectContainer(spacing: 4) {
                    HStack(spacing: 4) {
                        DockToolButton(title: "Annotate", systemImage: "highlighter",
                                       isSelected: dockMode == .annotate) {
                            withAnimation(.smooth) {
                                dockMode = dockMode == .annotate ? .none : .annotate
                            }
                        }
                        .accessibilityIdentifier("dock.annotate")
                        DockToolButton(title: "Fill & Sign", systemImage: "signature",
                                       isSelected: dockMode == .sign) {
                            withAnimation(.smooth) {
                                dockMode = dockMode == .sign ? .none : .sign
                            }
                        }
                        .accessibilityIdentifier("dock.sign")
                        DockToolButton(title: "Organize", systemImage: "square.grid.3x3",
                                       isSelected: false) {
                            sheet = .organize
                        }
                        .accessibilityIdentifier("dock.organize")
                        DockToolButton(title: "Tools", systemImage: "wrench.and.screwdriver",
                                       isSelected: false) {
                            sheet = .tools
                        }
                        .accessibilityIdentifier("dock.tools")
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .glassCard(cornerRadius: 24)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
            .disabled(placement != nil)
        }
        .animation(.smooth(duration: 0.3), value: dockMode)
        .animation(.smooth(duration: 0.3), value: placement)
    }

    private var placementHint: LocalizedStringKey {
        switch placement {
        case .ink: return "Draw on the page"
        case .shape: return "Drag on the page to draw the shape"
        default: return "Tap on the page to place it"
        }
    }

    @ViewBuilder
    private var subToolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if dockMode == .annotate {
                    subButton("Highlight", "highlighter") { applyMarkup(.highlight) }
                    subButton("Underline", "underline") { applyMarkup(.underline) }
                    subButton("Strike", "strikethrough") { applyMarkup(.strikethrough) }
                    colorMenu
                    subButton("Note", "note.text.badge.plus") { placement = .note }
                    subButton("Draw", "pencil.tip") { placement = .ink }
                    shapeMenu
                    subButton("Copy Selection", "doc.on.doc") { copySelection() }
                } else {
                    subButton("Text", "text.cursor") { placement = .text }
                    subButton("Signature", "signature") { placement = .signature }
                    subButton("New Signature", "scribble") { sheet = .signaturePad }
                    subButton("Initials", "person.text.rectangle") { placement = .initials }
                    subButton("Date", "calendar") { placement = .date }
                    subButton("Check", "checkmark") { placement = .check }
                    subButton("Cross", "xmark") { placement = .cross }
                    if currentPageHasFormFields {
                        Label("Form fields on this page — tap a field to fill it",
                              systemImage: "rectangle.and.pencil.and.ellipsis")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
    }

    private func subButton(_ title: LocalizedStringKey, _ icon: String,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
        .glassPill()
    }

    private var colorMenu: some View {
        Menu {
            ForEach([("Yellow", UIColor.yellow), ("Green", UIColor.green),
                     ("Pink", UIColor.systemPink), ("Blue", UIColor.systemBlue),
                     ("Red", UIColor.red), ("Black", UIColor.black)], id: \.0) { name, color in
                Button(name) { markupColor = color }
            }
        } label: {
            Label("Color", systemImage: "paintpalette")
                .foregroundStyle(Color(uiColor: markupColor))
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
        }
        .glassPill()
    }

    private var shapeMenu: some View {
        Menu {
            Button("Rectangle", systemImage: "rectangle") { placement = .shape(.rectangle) }
            Button("Circle", systemImage: "circle") { placement = .shape(.circle) }
            Button("Line", systemImage: "line.diagonal") { placement = .shape(.line) }
            Button("Arrow", systemImage: "arrow.up.right") { placement = .shape(.arrow) }
        } label: {
            Label("Shape", systemImage: "square.on.circle")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
        }
        .glassPill()
    }

    private var currentPageHasFormFields: Bool {
        guard let page = session.document.page(at: session.currentPageNumber - 1) else { return false }
        return page.annotations.contains { $0.type == PDFAnnotationSubtype.widget.rawValue }
    }

    // MARK: - Placement overlay

    private var placementOverlay: some View {
        GeometryReader { geometry in
            ZStack {
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                if case .ink = placement {
                                    dragPoints.append(value.location)
                                } else if case .shape = placement {
                                    dragPoints = [value.startLocation, value.location]
                                }
                            }
                            .onEnded { value in
                                handlePlacementEnd(value, in: geometry.size)
                                dragPoints = []
                            }
                    )
                if dragPoints.count > 1 {
                    Path { path in
                        path.move(to: dragPoints[0])
                        for point in dragPoints.dropFirst() { path.addLine(to: point) }
                    }
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                }
            }
        }
    }

    private func pagePoint(for viewPoint: CGPoint) -> (page: PDFPage, point: CGPoint)? {
        guard let pdfView = session.pdfView,
              let page = pdfView.page(for: viewPoint, nearest: false) else { return nil }
        let point = pdfView.convert(viewPoint, to: page)
        guard page.bounds(for: .cropBox).contains(point) else { return nil }
        return (page, point)
    }

    private func handlePlacementEnd(_ value: DragGesture.Value, in size: CGSize) {
        guard let placement else { return }
        switch placement {
        case .ink:
            guard let first = dragPoints.first,
                  let (page, _) = pagePoint(for: first) else { return }
            let points = dragPoints.compactMap { point -> CGPoint? in
                guard let pdfView = session.pdfView else { return nil }
                return pdfView.convert(point, to: page)
            }
            guard points.count > 1 else { return }
            session.pushUndoSnapshot()
            PDFEngine.addInk(page: page, points: points, color: markupColor,
                             lineWidth: 2.5)
            session.markDirty()
            // Stay armed: draw the next stroke, Cancel when done.
        case .shape(let kind):
            guard let (page, start) = pagePoint(for: value.startLocation),
                  let pdfView = session.pdfView else { return }
            let end = pdfView.convert(value.location, to: page)
            session.pushUndoSnapshot()
            if PDFEngine.addShape(page: page, kind: kind, from: start, to: end,
                                  color: markupColor) {
                session.markDirty()
            }
            self.placement = nil
        case .date, .check, .cross:
            guard let (page, point) = pagePoint(for: value.location) else { return }
            let text: String
            switch placement {
            case .date:
                let formatter = DateFormatter()
                formatter.dateStyle = .medium
                text = formatter.string(from: Date())
            case .check: text = "✓"
            default: text = "✗"
            }
            session.pushUndoSnapshot()
            PDFEngine.addTextBox(page: page, at: point, text: text,
                                 fontSize: placement == .date ? 14 : 22, color: .black)
            session.markDirty()
            if placement == .date { self.placement = nil }
        case .signature:
            guard let (page, point) = pagePoint(for: value.location) else { return }
            if let strokes = SignatureStore.load() {
                session.pushUndoSnapshot()
                PDFEngine.addSignature(page: page, strokes: strokes, at: point)
                session.markDirty()
                self.placement = nil
            } else {
                pendingPoint = (session.document.index(for: page), point)
                self.placement = nil
                sheet = .signaturePad
            }
        case .note, .text, .initials:
            guard let (page, point) = pagePoint(for: value.location) else { return }
            pendingPoint = (session.document.index(for: page), point)
            self.placement = nil
            sheet = .textEntry(placement)
        }
    }

    // MARK: - Actions

    private func applyMarkup(_ kind: PDFEngine.MarkupKind) {
        guard let selection = session.pdfView?.currentSelection,
              selection.string?.isEmpty == false else {
            message = String(localized: "Select some text on the page first, then tap Highlight, Underline or Strike.")
            return
        }
        session.pushUndoSnapshot()
        let added = PDFEngine.addMarkup(selection: selection, kind: kind, color: markupColor)
        if added > 0 {
            session.markDirty()
        } else {
            message = String(localized: "That selection could not be marked up.")
        }
    }

    private func copySelection() {
        if let text = session.pdfView?.currentSelection?.string, !text.isEmpty {
            UIPasteboard.general.string = text
        } else {
            message = String(localized: "Select some text on the page first.")
        }
    }

    @discardableResult
    private func save() -> Bool {
        if session.url != nil {
            if session.saveInPlace() {
                message = String(localized: "Saved.")
                return true
            }
            message = String(localized: "This file cannot be written in place. Use Save a Copy from Tools.")
            return false
        }
        exportCopy()
        return false
    }

    private func exportCopy() {
        session.refreshFormEditState()
        if let data = session.document.dataRepresentation() {
            exportIsSaveCopy = true
            exportItem = ExportItem(data: data, filename: session.title, type: .pdf)
        } else {
            message = String(localized: "This document could not be prepared for saving.")
        }
    }

    private func shareDocument() {
        session.refreshFormEditState()
        guard let data = session.document.dataRepresentation() else {
            message = String(localized: "Sharing failed.")
            return
        }
        let safeTitle = session.title.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(safeTitle).pdf")
        do {
            try data.write(to: url, options: .atomic)
            sheet = .share([url])
        } catch {
            message = String(localized: "Sharing failed.")
        }
    }

    private func handleMerge(_ result: Result<[URL], Error>) {
        switch result {
        case .failure:
            message = String(localized: "That file could not be opened as a PDF.")
            return
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            guard let other = PDFDocument(url: url), !other.isLocked, other.pageCount > 0 else {
                message = String(localized: "That PDF is locked or empty, so it cannot be merged.")
                return
            }
            let before = session.pageCount
            session.pushUndoSnapshot()
            PDFEngine.merge(into: session.document, from: other, at: session.pageCount)
            session.markDirty()
            message = String(localized: "Added \(session.pageCount - before) pages. The document now has \(session.pageCount) pages.")
        }
    }

    private func handleTool(_ tool: ToolKind) {
        // Let the Tools sheet finish dismissing before presenting next UI.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            switch tool {
            case .save: _ = save()
            case .saveCopy: exportCopy()
            case .share: shareDocument()
            case .print: printDocument()
            case .compress: sheet = .compress
            case .protect: sheet = .protect
            case .removePassword:
                if let data = session.document.dataRepresentation(),
                   let check = PDFDocument(data: data), !check.isLocked {
                    exportItem = ExportItem(data: data, filename: "\(session.title)-unlocked", type: .pdf)
                } else {
                    message = String(localized: "The password could not be removed from this copy.")
                }
            case .exportImages: exportCurrentPageImage()
            case .exportText:
                let text = PDFEngine.documentText(document: session.document)
                exportItem = ExportItem(data: Data(text.utf8), filename: session.title, type: .plainText)
            case .ocr: sheet = .ocr
            case .info: sheet = .info
            }
        }
    }

    private func exportCurrentPageImage() {
        session.clampCurrentPage()
        guard let page = session.document.page(at: session.currentPageNumber - 1),
              let data = PDFEngine.exportPageImage(page: page, jpeg: false) else {
            message = String(localized: "This page could not be exported as an image.")
            return
        }
        exportItem = ExportItem(data: data,
                                filename: "\(session.title)-page-\(session.currentPageNumber)",
                                type: .png)
    }

    private func printDocument() {
        guard let data = session.document.dataRepresentation() else { return }
        let controller = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.outputType = .general
        info.jobName = session.title
        controller.printInfo = info
        controller.printingItem = data
        controller.present(animated: true, completionHandler: nil)
    }

    // MARK: - Sheets

    @ViewBuilder
    private func sheetContent(_ item: ViewerSheet) -> some View {
        switch item {
        case .search: SearchPanel(session: session)
        case .outline: OutlinePanel(session: session)
        case .thumbnails: ThumbnailsPanel(session: session)
        case .annotations: AnnotationsPanel(session: session)
        case .organize:
            OrganizePanel(session: session, onMergeRequest: {
                sheet = nil
                Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
                    importingMerge = true
                }
            }, onExport: { data, filename, type in
                sheet = nil
                Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
                    exportItem = ExportItem(data: data, filename: filename, type: type)
                }
            })
        case .tools: ToolsPanel(session: session, onTool: { handleTool($0) })
        case .info: DocumentInfoSheet(session: session)
        case .signaturePad:
            SignaturePadView { strokes in
                SignatureStore.save(strokes)
                if let pending = pendingPoint,
                   let page = session.document.page(at: pending.pageIndex) {
                    session.pushUndoSnapshot()
                    PDFEngine.addSignature(page: page, strokes: strokes, at: pending.point)
                    session.markDirty()
                    pendingPoint = nil
                } else {
                    placement = .signature
                }
            }
        case .ocr: OCRSheet(session: session)
        case .goToPage: GoToPageSheet(session: session)
        case .protect: ProtectSheet(session: session)
        case .compress: CompressSheet(session: session)
        case .textEntry(let kind):
            TextEntrySheet(
                title: kind == .note ? "Sticky Note" : kind == .initials ? "Initials" : "Add Text",
                placeholder: kind == .note ? "Note text" : "Text"
            ) { text in
                guard let pending = pendingPoint,
                      let page = session.document.page(at: pending.pageIndex) else { return }
                session.pushUndoSnapshot()
                switch kind {
                case .note:
                    PDFEngine.addNote(page: page, at: pending.point, text: text, color: .yellow)
                case .initials:
                    PDFEngine.addTextBox(page: page, at: pending.point, text: text, fontSize: 18)
                default:
                    PDFEngine.addTextBox(page: page, at: pending.point, text: text, fontSize: 16)
                }
                session.markDirty()
                pendingPoint = nil
            }
        case .share(let urls):
            ActivityView(items: urls)
        }
    }

    // MARK: - Unlock

    private var unlockOverlay: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock.fill")
                .font(.largeTitle)
                .foregroundStyle(Color.accentColor)
            Text("This PDF is password protected")
                .font(.headline)
            SecureField("Password", text: $unlockPassword)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 300)
            if unlockFailed {
                Text("Wrong password. Try again.")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            Button("Unlock") {
                unlockFailed = !session.unlock(password: unlockPassword)
                if !unlockFailed {
                    unlockPassword = ""
                    if let url = session.url {
                        model.recents.add(url: url, document: session.document)
                    }
                }
            }
            .buttonStyle(.glass)
            .tint(.red)
            .disabled(unlockPassword.isEmpty)
        }
        .padding(28)
        .glassCard(cornerRadius: 24)
        .padding(24)
    }
}
