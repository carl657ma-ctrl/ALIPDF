import Foundation
import PDFKit
import UIKit
import Vision

/// All real PDF operations, native PDFKit / CoreGraphics / Vision only.
/// Every function here is exercised by AliPDFTests at this public seam.
@MainActor
enum PDFEngine {

    // MARK: - Creation

    static func blankDocument() -> PDFDocument {
        let format = UIGraphicsPDFRendererFormat()
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842), format: format)
        let data = renderer.pdfData { context in
            context.beginPage()
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 595, height: 842))
        }
        return PDFDocument(data: data) ?? PDFDocument()
    }

    static func document(fromImages images: [UIImage]) -> PDFDocument {
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842))
        let data = renderer.pdfData { context in
            for image in images {
                let pageRect = CGRect(x: 0, y: 0, width: 595, height: 842)
                context.beginPage(withBounds: pageRect, pageInfo: [:])
                UIColor.white.setFill()
                context.fill(pageRect)
                let scale = min(pageRect.width / max(image.size.width, 1),
                                pageRect.height / max(image.size.height, 1))
                let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                let origin = CGPoint(x: (pageRect.width - size.width) / 2,
                                     y: (pageRect.height - size.height) / 2)
                image.draw(in: CGRect(origin: origin, size: size))
            }
        }
        return PDFDocument(data: data) ?? PDFDocument()
    }

    /// Deterministic multi-page sample used by unit tests (searchable text).
    static func sampleDocument(pages: Int = 3) -> PDFDocument {
        let pageRect = CGRect(x: 0, y: 0, width: 595, height: 842)
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect)
        let data = renderer.pdfData { context in
            for index in 0..<pages {
                context.beginPage()
                let title = "AliPDF Sample Page \(index + 1)"
                let body = "This page contains searchable text for testing. Page number \(index + 1)."
                (title as NSString).draw(at: CGPoint(x: 48, y: 64),
                                         withAttributes: [.font: UIFont.boldSystemFont(ofSize: 24)])
                (body as NSString).draw(in: CGRect(x: 48, y: 120, width: 500, height: 120),
                                        withAttributes: [.font: UIFont.systemFont(ofSize: 15)])
            }
        }
        return PDFDocument(data: data) ?? PDFDocument()
    }

    // MARK: - Organize

    static func merge(into document: PDFDocument, from other: PDFDocument, at insertionIndex: Int) {
        var index = min(max(insertionIndex, 0), document.pageCount)
        for pageIndex in 0..<other.pageCount {
            guard let page = other.page(at: pageIndex)?.copy() as? PDFPage else { continue }
            document.insert(page, at: index)
            index += 1
        }
    }

    static func extract(document: PDFDocument, pageIndices: [Int]) -> PDFDocument {
        let result = PDFDocument()
        var insertion = 0
        for index in pageIndices.sorted() where index >= 0 && index < document.pageCount {
            guard let page = document.page(at: index)?.copy() as? PDFPage else { continue }
            result.insert(page, at: insertion)
            insertion += 1
        }
        return result
    }

    /// Parses "1-3, 5, 8-9" (1-based) into sorted unique 0-based indices within range.
    static func parsePageRange(_ text: String, pageCount: Int) -> [Int] {
        var result = Set<Int>()
        for part in text.split(separator: ",") {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            if trimmed.contains("-") {
                let bounds = trimmed.split(separator: "-").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
                guard bounds.count == 2 else { continue }
                // Clamp before looping: "1-999999999" must not spin.
                let low = max(min(bounds[0], bounds[1]), 1)
                let high = min(max(bounds[0], bounds[1]), pageCount)
                guard low <= high else { continue }
                for page in low...high { result.insert(page - 1) }
            } else if let page = Int(trimmed), page >= 1, page <= pageCount {
                result.insert(page - 1)
            }
        }
        return result.sorted()
    }

    static func rotate(page: PDFPage, by degrees: Int) {
        page.rotation = ((page.rotation + degrees) % 360 + 360) % 360
    }

    static func insertBlankPage(into document: PDFDocument, at index: Int) {
        let blank = blankDocument()
        guard let page = blank.page(at: 0)?.copy() as? PDFPage else { return }
        document.insert(page, at: min(max(index, 0), document.pageCount))
    }

    // MARK: - Search / outline / annotations

    static func search(document: PDFDocument, query: String) -> [PDFSelection] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        return document.findString(trimmed, withOptions: [.caseInsensitive])
    }

    struct OutlineItem: Identifiable {
        let id = UUID()
        let label: String
        let pageIndex: Int
        let depth: Int
    }

    static func outlineItems(document: PDFDocument) -> [OutlineItem] {
        guard let root = document.outlineRoot else { return [] }
        var items: [OutlineItem] = []
        func walk(_ outline: PDFOutline, depth: Int) {
            for childIndex in 0..<outline.numberOfChildren {
                guard let child = outline.child(at: childIndex) else { continue }
                var pageIndex = -1
                if let page = child.destination?.page {
                    let index = document.index(for: page)
                    if index >= 0, index < document.pageCount { pageIndex = index }
                }
                items.append(OutlineItem(label: child.label ?? "—", pageIndex: pageIndex, depth: depth))
                walk(child, depth: depth + 1)
            }
        }
        walk(root, depth: 0)
        return items
    }

    struct AnnotationItem: Identifiable {
        let id = UUID()
        let pageIndex: Int
        let typeName: String
        let contents: String
        let annotation: PDFAnnotation
    }

    static func annotationItems(document: PDFDocument) -> [AnnotationItem] {
        var items: [AnnotationItem] = []
        for pageIndex in 0..<document.pageCount {
            guard let page = document.page(at: pageIndex) else { continue }
            for annotation in page.annotations where !(annotation.type ?? "").lowercased().contains("widget") && !(annotation.type ?? "").lowercased().contains("popup") {
                items.append(AnnotationItem(
                    pageIndex: pageIndex,
                    typeName: annotation.type ?? "Annotation",
                    contents: annotation.contents ?? "",
                    annotation: annotation))
            }
        }
        return items
    }

    // MARK: - Annotate

    enum MarkupKind {
        case highlight, underline, strikethrough
        var subtype: PDFAnnotationSubtype {
            switch self {
            case .highlight: return .highlight
            case .underline: return .underline
            case .strikethrough: return .strikeOut
            }
        }
    }

    @discardableResult
    static func addMarkup(selection: PDFSelection, kind: MarkupKind, color: UIColor) -> Int {
        var added = 0
        for line in selection.selectionsByLine() {
            for page in line.pages {
                let bounds = line.bounds(for: page)
                guard bounds.width > 0, bounds.height > 0 else { continue }
                let annotation = PDFAnnotation(bounds: bounds, forType: kind.subtype, withProperties: nil)
                // Exact text shape, not just the bounding rectangle.
                annotation.quadrilateralPoints = [
                    CGPoint(x: 0, y: bounds.height), CGPoint(x: bounds.width, y: bounds.height),
                    CGPoint(x: 0, y: 0), CGPoint(x: bounds.width, y: 0)
                ].map { NSValue(cgPoint: $0) }
                annotation.color = color
                page.addAnnotation(annotation)
                added += 1
            }
        }
        return added
    }

    static func addNote(page: PDFPage, at point: CGPoint, text: String, color: UIColor) {
        let bounds = CGRect(x: point.x - 12, y: point.y - 12, width: 24, height: 24)
        let annotation = PDFAnnotation(bounds: bounds, forType: .text, withProperties: nil)
        annotation.contents = text
        annotation.color = color
        page.addAnnotation(annotation)
    }

    static func addInk(page: PDFPage, points: [CGPoint], color: UIColor, lineWidth: CGFloat) {
        guard points.count > 1 else { return }
        let path = UIBezierPath()
        path.move(to: points[0])
        for point in points.dropFirst() { path.addLine(to: point) }
        path.lineWidth = lineWidth
        var bounds = path.bounds
        bounds = bounds.insetBy(dx: -lineWidth, dy: -lineWidth)
        let annotation = PDFAnnotation(bounds: bounds, forType: .ink, withProperties: nil)
        annotation.color = color
        let border = PDFBorder()
        border.lineWidth = lineWidth
        annotation.border = border
        annotation.add(path)
        page.addAnnotation(annotation)
    }

    enum ShapeKind: Equatable { case rectangle, circle, line, arrow }

    @discardableResult
    static func addShape(page: PDFPage, kind: ShapeKind, from start: CGPoint, to end: CGPoint, color: UIColor) -> Bool {
        let bounds = CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
                            width: abs(end.x - start.x), height: abs(end.y - start.y))
        guard bounds.width > 4 || bounds.height > 4 else { return false }
        let subtype: PDFAnnotationSubtype
        switch kind {
        case .rectangle: subtype = .square
        case .circle: subtype = .circle
        case .line, .arrow: subtype = .line
        }
        let annotation = PDFAnnotation(bounds: bounds.insetBy(dx: -2, dy: -2),
                                       forType: subtype, withProperties: nil)
        annotation.color = color
        let border = PDFBorder()
        border.lineWidth = 2
        annotation.border = border
        if kind == .line || kind == .arrow {
            annotation.startPoint = start
            annotation.endPoint = end
            if kind == .arrow {
                annotation.endLineStyle = .closedArrow
            }
        }
        page.addAnnotation(annotation)
        return true
    }

    static func addTextBox(page: PDFPage, at point: CGPoint, text: String,
                           fontSize: CGFloat = 16, color: UIColor = .black) {
        let font = UIFont.systemFont(ofSize: fontSize)
        let size = (text as NSString).size(withAttributes: [.font: font])
        let pageBounds = page.bounds(for: .cropBox)
        let width = min(size.width + 12, pageBounds.width)
        let height = size.height + 10
        // Centred on the tap, clamped fully onto the page.
        let x = min(max(point.x - width / 2, pageBounds.minX), pageBounds.maxX - width)
        let y = min(max(point.y - height / 2, pageBounds.minY), pageBounds.maxY - height)
        let bounds = CGRect(x: x, y: y, width: width, height: height)
        let annotation = PDFAnnotation(bounds: bounds, forType: .freeText, withProperties: nil)
        annotation.contents = text
        annotation.font = font
        annotation.fontColor = color
        annotation.color = UIColor.clear
        annotation.alignment = .left
        page.addAnnotation(annotation)
    }

    /// Signature placed as a real ink annotation (persists in the PDF file).
    /// `strokes` are normalized points (0...1) captured on the signature pad.
    @discardableResult
    static func addSignature(page: PDFPage, strokes: [[CGPoint]], at point: CGPoint,
                             width: CGFloat = 200, color: UIColor = .black) -> Bool {
        let pageBounds = page.bounds(for: .cropBox)
        let placedWidth = min(width, pageBounds.width)
        let height = placedWidth * 0.4
        let origin = CGPoint(
            x: min(max(point.x - placedWidth / 2, pageBounds.minX), pageBounds.maxX - placedWidth),
            y: min(max(point.y - height / 2, pageBounds.minY), pageBounds.maxY - height))
        var placed = false
        for stroke in strokes where stroke.count > 1 {
            let mapped = stroke.map {
                CGPoint(x: origin.x + $0.x * placedWidth, y: origin.y + (1 - $0.y) * height)
            }
            addInk(page: page, points: mapped, color: color, lineWidth: 2.5)
            placed = true
        }
        return placed
    }

    // MARK: - Export / tools

    static func documentText(document: PDFDocument) -> String {
        (0..<document.pageCount).map { index in
            let text = document.page(at: index)?.string ?? ""
            return "--- Page \(index + 1) ---\n\(text)"
        }
        .joined(separator: "\n\n")
    }

    static func exportPageImage(page: PDFPage, jpeg: Bool, scale: CGFloat = 3) -> Data? {
        let bounds = page.bounds(for: .cropBox)
        let size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        let image = page.thumbnail(of: size, for: .cropBox)
        return jpeg ? image.jpegData(compressionQuality: 0.9) : image.pngData()
    }

    /// Image-based compression: pages are re-rendered at the chosen DPI/JPEG
    /// quality. Honest trade-off (documented in UI): embedded text becomes
    /// part of the image, so this is for shrinking scans/photos, and the app
    /// only offers it as a separate copy with before/after sizes shown.
    static func compressedData(document: PDFDocument, dpi: CGFloat, quality: CGFloat) -> Data {
        let scale = dpi / 72.0
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842))
        return renderer.pdfData { context in
            for index in 0..<document.pageCount {
                guard let page = document.page(at: index) else { continue }
                let bounds = page.bounds(for: .cropBox)
                let pageRect = CGRect(origin: .zero, size: bounds.size)
                context.beginPage(withBounds: pageRect, pageInfo: [:])
                let imageSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)
                let rendered = page.thumbnail(of: imageSize, for: .cropBox)
                if let jpeg = rendered.jpegData(compressionQuality: quality),
                   let compressed = UIImage(data: jpeg) {
                    compressed.draw(in: pageRect)
                } else {
                    rendered.draw(in: pageRect)
                }
            }
        }
    }

    /// Real password encryption via CoreGraphics PDF context auxiliary info.
    static func protectedData(document: PDFDocument, password: String) -> Data? {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData) else { return nil }
        let auxiliary: [CFString: Any] = [
            kCGPDFContextUserPassword: password,
            kCGPDFContextOwnerPassword: password,
            kCGPDFContextEncryptionKeyLength: 128,
            kCGPDFContextAllowsPrinting: true,
            kCGPDFContextAllowsCopying: true
        ]
        guard let context = CGContext(consumer: consumer, mediaBox: nil,
                                      auxiliary as CFDictionary) else { return nil }
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            var mediaBox = page.bounds(for: .mediaBox)
            context.beginPage(mediaBox: &mediaBox)
            page.draw(with: .mediaBox, to: context)
            context.endPage()
        }
        context.closePDF()
        return data as Data
    }

    /// Copy of an unlocked document with encryption removed. PDFKit keeps
    /// encryption when saving an unlocked document, so pages are copied
    /// into a fresh document instead.
    static func unlockedData(document: PDFDocument) -> Data? {
        let copy = PDFDocument()
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index)?.copy() as? PDFPage else { return nil }
            copy.insert(page, at: copy.pageCount)
        }
        guard copy.pageCount == document.pageCount else { return nil }
        return copy.dataRepresentation()
    }

    static func setMetadata(document: PDFDocument, title: String, author: String) {
        var attributes = document.documentAttributes ?? [:]
        attributes[PDFDocumentAttribute.titleAttribute] = title
        attributes[PDFDocumentAttribute.authorAttribute] = author
        document.documentAttributes = attributes
    }

    static func metadata(document: PDFDocument) -> (title: String, author: String) {
        let attributes = document.documentAttributes ?? [:]
        return (attributes[PDFDocumentAttribute.titleAttribute] as? String ?? "",
                attributes[PDFDocumentAttribute.authorAttribute] as? String ?? "")
    }

    // MARK: - OCR (Vision)

    static func ocrText(page: PDFPage) async -> String {
        let bounds = page.bounds(for: .cropBox)
        let size = CGSize(width: bounds.width * 3, height: bounds.height * 3)
        let image = page.thumbnail(of: size, for: .cropBox)
        guard let png = image.pngData() else { return "" }
        return await Task.detached(priority: .userInitiated) {
            recognizeText(pngData: png)
        }.value
    }

    nonisolated static func recognizeText(pngData: Data) -> String {
        guard let image = UIImage(data: pngData), let cgImage = image.cgImage else { return "" }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["ar-SA", "en-US"]
        request.automaticallyDetectsLanguage = true
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return ""
        }
        let observations = request.results ?? []
        return observations
            .compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n")
    }
}
