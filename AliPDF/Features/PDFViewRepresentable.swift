import PDFKit
import SwiftUI
import UIKit

struct PDFViewRepresentable: UIViewRepresentable {
    let session: DocumentSession
    let displayMode: String
    let darkBackground: Bool
    let version: Int

    func makeCoordinator() -> Coordinator {
        Coordinator(session: session)
    }

    func makeUIView(context: Context) -> PDFView {
        let pdfView = PDFView()
        pdfView.autoScales = true
        pdfView.displaysPageBreaks = true
        pdfView.pageBreakMargins = UIEdgeInsets(top: 10, left: 0, bottom: 10, right: 0)
        pdfView.document = session.document
        session.pdfView = pdfView
        context.coordinator.observe(pdfView)
        apply(to: pdfView)
        return pdfView
    }

    func updateUIView(_ pdfView: PDFView, context: Context) {
        context.coordinator.session = session
        // Only a genuinely new document object (undo, reopen) resets the
        // view. In-place edits (annotations, organize) must NOT reset
        // scroll position, zoom or selection.
        if pdfView.document !== session.document {
            let targetIndex = min(max(session.currentPageNumber - 1, 0),
                                  max(session.document.pageCount - 1, 0))
            pdfView.document = session.document
            if let page = session.document.page(at: targetIndex) {
                pdfView.go(to: page)
                session.currentPageNumber = targetIndex + 1
            }
        }
        session.pdfView = pdfView
        apply(to: pdfView)
    }

    private func apply(to pdfView: PDFView) {
        switch displayMode {
        case "single":
            pdfView.displayMode = .singlePage
            pdfView.displayDirection = .vertical
        case "horizontal":
            pdfView.displayMode = .singlePage
            pdfView.displayDirection = .horizontal
        default:
            pdfView.displayMode = .singlePageContinuous
            pdfView.displayDirection = .vertical
        }
        pdfView.backgroundColor = darkBackground ? UIColor(white: 0.08, alpha: 1)
                                                 : UIColor.secondarySystemBackground
    }

    @MainActor
    final class Coordinator: NSObject {
        var session: DocumentSession
        nonisolated(unsafe) private var observers: [NSObjectProtocol] = []

        init(session: DocumentSession) {
            self.session = session
        }

        func observe(_ pdfView: PDFView) {
            let center = NotificationCenter.default
            observers.append(center.addObserver(
                forName: .PDFViewPageChanged, object: pdfView, queue: .main
            ) { [weak self, weak pdfView] _ in
                MainActor.assumeIsolated {
                    guard let self, let pdfView, let page = pdfView.currentPage else { return }
                    let index = self.session.document.index(for: page)
                    if index >= 0, index < self.session.document.pageCount {
                        self.session.currentPageNumber = index + 1
                    }
                    self.session.refreshFormEditState()
                }
            })
        }

        deinit {
            observers.forEach { NotificationCenter.default.removeObserver($0) }
        }
    }
}
