import PDFKit
import UIKit
import XCTest
@testable import AliPDF

@MainActor
final class AliPDFTests: XCTestCase {

    override class func setUp() {
        super.setUp()
        XCTestObservationCenter.shared.addTestObserver(CIAnnotationObserver())
    }


    func testSampleDocumentHasPagesAndSearchableText() {
        let document = PDFEngine.sampleDocument(pages: 3)
        XCTAssertEqual(document.pageCount, 3)
        let results = PDFEngine.search(document: document, query: "searchable")
        XCTAssertEqual(results.count, 3)
        XCTAssertTrue(PDFEngine.documentText(document: document).contains("AliPDF Sample"))
    }

    func testMergeCombinesPageCounts() {
        let first = PDFEngine.sampleDocument(pages: 2)
        let second = PDFEngine.sampleDocument(pages: 3)
        PDFEngine.merge(into: first, from: second, at: first.pageCount)
        XCTAssertEqual(first.pageCount, 5)
    }

    func testExtractAndSplitRangeParsing() {
        let document = PDFEngine.sampleDocument(pages: 5)
        XCTAssertEqual(PDFEngine.parsePageRange("1-3,5", pageCount: 5), [0, 1, 2, 4])
        XCTAssertEqual(PDFEngine.parsePageRange("9, 2-1", pageCount: 5), [0, 1])
        XCTAssertEqual(PDFEngine.parsePageRange("", pageCount: 5), [])
        let extracted = PDFEngine.extract(document: document, pageIndices: [1, 3])
        XCTAssertEqual(extracted.pageCount, 2)
    }

    func testRotateAndInsertBlankAndDelete() {
        let document = PDFEngine.sampleDocument(pages: 2)
        let page = document.page(at: 0)
        XCTAssertNotNil(page)
        if let page {
            PDFEngine.rotate(page: page, by: 90)
            XCTAssertEqual(page.rotation, 90)
            PDFEngine.rotate(page: page, by: 270)
            XCTAssertEqual(page.rotation, 0)
        }
        PDFEngine.insertBlankPage(into: document, at: 1)
        XCTAssertEqual(document.pageCount, 3)
        document.removePage(at: 1)
        XCTAssertEqual(document.pageCount, 2)
    }

    func testAnnotationsAddAndRemove() {
        let document = PDFEngine.sampleDocument(pages: 1)
        guard let page = document.page(at: 0) else {
            XCTFail("missing page")
            return
        }
        let before = page.annotations.count
        PDFEngine.addNote(page: page, at: CGPoint(x: 100, y: 700), text: "Hello", color: .yellow)
        PDFEngine.addTextBox(page: page, at: CGPoint(x: 80, y: 600), text: "Ali")
        PDFEngine.addInk(page: page,
                         points: [CGPoint(x: 80, y: 500), CGPoint(x: 140, y: 520), CGPoint(x: 200, y: 500)],
                         color: .red, lineWidth: 2.5)
        PDFEngine.addShape(page: page, kind: .rectangle,
                           from: CGPoint(x: 80, y: 400), to: CGPoint(x: 220, y: 460), color: .blue)
        PDFEngine.addSignature(page: page,
                               strokes: [[CGPoint(x: 0.1, y: 0.8), CGPoint(x: 0.5, y: 0.2), CGPoint(x: 0.9, y: 0.7)]],
                               at: CGPoint(x: 300, y: 300))
        // PDFKit adds a popup child for the sticky note, so the raw count
        // is +6 while the user-facing list shows the 5 real annotations.
        XCTAssertEqual(page.annotations.count, before + 6)
        XCTAssertEqual(PDFEngine.annotationItems(document: document).count, before + 5)
        // Annotations survive a save/reload round trip.
        let data = document.dataRepresentation()
        XCTAssertNotNil(data)
        if let data, let reloaded = PDFDocument(data: data) {
            XCTAssertEqual(reloaded.page(at: 0)?.annotations.count, before + 6)
        }
        if let last = page.annotations.last {
            page.removeAnnotation(last)
        }
        XCTAssertEqual(page.annotations.count, before + 5)
    }

    func testMarkupOnSelection() {
        let document = PDFEngine.sampleDocument(pages: 1)
        let results = PDFEngine.search(document: document, query: "searchable")
        guard let selection = results.first, let page = document.page(at: 0) else {
            XCTFail("no selection")
            return
        }
        let before = page.annotations.count
        let added = PDFEngine.addMarkup(selection: selection, kind: .highlight, color: .yellow)
        XCTAssertGreaterThan(added, 0)
        XCTAssertGreaterThan(page.annotations.count, before)
    }

    func testProtectProducesLockedDocumentUnlockableWithPassword() {
        let document = PDFEngine.sampleDocument(pages: 2)
        let data = PDFEngine.protectedData(document: document, password: "secret123")
        XCTAssertNotNil(data)
        guard let data, let locked = PDFDocument(data: data) else {
            XCTFail("protected document did not load")
            return
        }
        XCTAssertTrue(locked.isEncrypted)
        XCTAssertTrue(locked.isLocked)
        XCTAssertFalse(locked.unlock(withPassword: "wrong"))
        XCTAssertTrue(locked.unlock(withPassword: "secret123"))
        XCTAssertEqual(locked.pageCount, 2)
    }

    func testCompressProducesValidDocument() {
        let document = PDFEngine.sampleDocument(pages: 2)
        let data = PDFEngine.compressedData(document: document, dpi: 110, quality: 0.5)
        XCTAssertFalse(data.isEmpty)
        let compressed = PDFDocument(data: data)
        XCTAssertEqual(compressed?.pageCount, 2)
    }

    func testExportPageImageAndMetadata() {
        let document = PDFEngine.sampleDocument(pages: 1)
        guard let page = document.page(at: 0) else {
            XCTFail("missing page")
            return
        }
        XCTAssertFalse(PDFEngine.exportPageImage(page: page, jpeg: false)?.isEmpty ?? true)
        XCTAssertFalse(PDFEngine.exportPageImage(page: page, jpeg: true)?.isEmpty ?? true)
        PDFEngine.setMetadata(document: document, title: "My Title", author: "Ali")
        let meta = PDFEngine.metadata(document: document)
        XCTAssertEqual(meta.title, "My Title")
        XCTAssertEqual(meta.author, "Ali")
    }

    func testBlankAndImagesDocuments() {
        XCTAssertEqual(PDFEngine.blankDocument().pageCount, 1)
        let image = UIGraphicsImageRenderer(size: CGSize(width: 200, height: 200)).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 200, height: 200))
        }
        XCTAssertEqual(PDFEngine.document(fromImages: [image, image]).pageCount, 2)
    }

    func testRecentsStoreLogic() {
        let store = RecentsStore()
        store.clear()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("alipdf-test.pdf")
        let document = PDFEngine.sampleDocument(pages: 1)
        XCTAssertTrue(document.write(to: url))
        store.add(url: url, document: document)
        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.items.first?.pageCount, 1)
        XCTAssertNotNil(store.items.first.flatMap { store.resolve($0) })
        if let item = store.items.first {
            store.remove(item)
        }
        XCTAssertTrue(store.items.isEmpty)
        try? FileManager.default.removeItem(at: url)
    }

    func testParsePageRangeClampsHugeRange() {
        XCTAssertEqual(PDFEngine.parsePageRange("1-999999999", pageCount: 3), [0, 1, 2])
        XCTAssertEqual(PDFEngine.parsePageRange("0,4,-2", pageCount: 3), [])
    }

    func testGoToPageClampsAndUndoClamps() {
        let session = DocumentSession(document: PDFEngine.sampleDocument(pages: 3),
                                      url: nil, title: "Test")
        session.goTo(pageIndex: 99)
        XCTAssertEqual(session.currentPageNumber, 3)
        session.goTo(pageIndex: -5)
        XCTAssertEqual(session.currentPageNumber, 1)
        session.pushUndoSnapshot()
        session.document.removePage(at: 2)
        session.document.removePage(at: 1)
        session.currentPageNumber = 3
        session.markDirty()
        XCTAssertEqual(session.currentPageNumber, 1)
        XCTAssertTrue(session.performUndo())
        XCTAssertEqual(session.pageCount, 3)
    }

    func testRecentsSameTitleDifferentFilesBothKept() {
        let store = RecentsStore()
        store.clear()
        let dirA = FileManager.default.temporaryDirectory.appendingPathComponent("alipdf-a", isDirectory: true)
        let dirB = FileManager.default.temporaryDirectory.appendingPathComponent("alipdf-b", isDirectory: true)
        try? FileManager.default.createDirectory(at: dirA, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: dirB, withIntermediateDirectories: true)
        let urlA = dirA.appendingPathComponent("same.pdf")
        let urlB = dirB.appendingPathComponent("same.pdf")
        let document = PDFEngine.sampleDocument(pages: 1)
        XCTAssertTrue(document.write(to: urlA))
        XCTAssertTrue(document.write(to: urlB))
        store.add(url: urlA, document: document)
        store.add(url: urlB, document: document)
        XCTAssertEqual(store.items.count, 2)
        store.add(url: urlA, document: document)
        XCTAssertEqual(store.items.count, 2)
        store.clear()
        try? FileManager.default.removeItem(at: dirA)
        try? FileManager.default.removeItem(at: dirB)
    }

    func testRemovePasswordCopyIsUnlocked() {
        let document = PDFEngine.sampleDocument(pages: 1)
        guard let data = PDFEngine.protectedData(document: document, password: "secret123"),
              let locked = PDFDocument(data: data) else {
            XCTFail("protected document did not load")
            return
        }
        XCTAssertTrue(locked.unlock(withPassword: "secret123"))
        let copy = PDFEngine.unlockedData(document: locked).flatMap { PDFDocument(data: $0) }
        XCTAssertNotNil(copy)
        XCTAssertEqual(copy?.isLocked, false)
    }

    func testSignatureStoreRoundTrip() {
        let strokes = [[CGPoint(x: 0.1, y: 0.2), CGPoint(x: 0.9, y: 0.8)]]
        SignatureStore.save(strokes)
        let loaded = SignatureStore.load()
        XCTAssertEqual(loaded?.count, 1)
        XCTAssertEqual(loaded?.first?.count, 2)
    }
}

// TEMPORARY CI diagnostics: surface failures as GitHub annotations.
final class CIAnnotationObserver: NSObject, XCTestObservation {
    func testCase(_ testCase: XCTestCase, didRecord issue: XCTIssue) {
        let msg = issue.compactDescription.replacingOccurrences(of: "\n", with: " ")
        print("::error::TESTFAIL \(testCase.name) \(msg)")
    }
    func testCaseDidFinish(_ testCase: XCTestCase) {
        let failures = testCase.testRun?.failureCount ?? -1
        if failures != 0 {
            print("::warning::TESTRESULT \(testCase.name) failures=\(failures)")
        }
    }
}
