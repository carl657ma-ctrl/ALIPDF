# AGENTS.md — AliPDF Engineering Guide

Permanent technical source of truth for **AliPDF**. Follow it across versions
without redesigning from scratch.

## Identity & Targets
- **App Name**: AliPDF
- **Bundle Identifier**: `com.ali.alipdf` (immutable across versions so
  LiveContainer/SideStore updates and saved data survive)
- **Install route (Ali, 2026-12-26)**: guest app **inside LiveContainer**
  (JIT-less, no extra signing slot). Unsigned IPA from GitHub Actions.
  A LiveContainer guest is NOT registered system-wide: Always Open With /
  default PDF handler does NOT work there, and PDFs cannot open into
  AliPDF directly from Files. UI must never promise it; entry path is
  in-app Open PDF picker + Recents. `CFBundleDocumentTypes`
  (com.adobe.pdf, Editor, LSHandlerRank Alternate) + `onOpenURL` are kept
  anyway — harmless in LiveContainer, enables standalone later.
- **Primary device**: iPhone 13; universal iPad (`TARGETED_DEVICE_FAMILY 1,2`)
- **Minimum OS**: iOS 26.0; Swift 6, strict concurrency complete,
  warnings-as-errors; XcodeGen `project.yml` is the source of truth
  (never hand-edit the generated .xcodeproj).
- **Zero external dependencies**: native PDFKit + Vision + SwiftUI/UIKit
  interop only. No accounts/ads/analytics/network. No paid entitlements,
  extensions, widgets, app groups, iCloud, push.
- **IPA size budget**: < 40 MB (verify-ipa.sh enforces).

## Hard lessons carried from AliPlay
1. Exactly ONE `.fileImporter`, ONE item-based `.sheet`, ONE
   `.fileExporter` per view (enum-driven). Multiple presentation modifiers
   on one view kill picker presentation after first use.
2. Liquid Glass needs an ambient gradient/blurred-colour backdrop to
   refract; flat black/solid = invisible glass. `.glass` with accent
   tint, not flat `.glassProminent` over black.
3. Zero dead controls: every visible control performs a real action;
   unsupported things are hidden or documented honestly, never faked.
4. Security-scoped access balanced start/stop; open in place, no sandbox
   copy for viewing; stale/moved recents fail with a clean message.
5. CI: macos-26-intel runner, newest stable Xcode, XcodeGen 2.49.1,
   unsigned arm64 IPA + verify script, iPhone/iPad UI tests with
   numbered screenshot artifacts.

## Architecture
```
AliPDF/
├── App/        # AliPDFApp, RootView (onOpenURL → viewer)
├── Core/       # PDFEngine (all operations), AppModel/Session/Recents
├── Features/   # Home, Viewer, Panels, ViewerSheets, SignaturePad, Settings
├── Shared/     # AmbientBackdrop, glass modifiers, DockToolButton
└── Resources/  # Info.plist, PrivacyInfo, Localizable.xcstrings (en+ar),
                # AppIcon.icon (layered), Assets, Sample.pdf
```
- `PDFEngine` is the test seam: merge/split/extract/rotate/annotate/
  search/protect/compress/export/OCR are unit-tested in AliPDFTests.
- `DocumentSession`: dirty state, snapshot undo (≤20, ≤40 MB docs),
  save-in-place with Save-a-Copy fallback, locked-document unlock.
- Signature is stored as normalized strokes and placed as a real ink
  annotation so it persists in the PDF file.

## Simplicity rule (Ali, 2026-12-26)
«واجهته بسيطه مو بتعقيد ادوبي و اهمشي الدقه و الخفه و مابيه غباء» — simple
interface, not Adobe complexity; accuracy and lightness first; no dumb
behaviour. Reading screen = back/title/search/share/more + page pill +
4-item dock only; tools appear only in their mode/panel; one door per
action; no silently-dead controls (disabled with visible state instead);
no modal alerts for trivial visible actions.

## Promised-Controls Ledger
Status key: Implemented = code complete locally, awaiting first CI run +
device test inside LiveContainer (do not claim verified until then).

| Area | Control | Status |
|---|---|---|
| Home | Open PDF (in place, security-scoped) | Implemented |
| Home | Recents thumbnails/search/sort/remove | Implemented |
| Home | Blank PDF / From Images / Sample | Implemented |
| Home | Opening tip (honest LiveContainer wording) | Implemented |
| Home | Settings (theme, display, tip, clear recents, about) | Implemented |
| Viewer | Continuous/single/horizontal, zoom, page pill, go-to-page | Implemented |
| Viewer | Search + results navigation | Implemented |
| Viewer | Outline, thumbnails, annotations panels | Implemented |
| Viewer | Dark background, undo, unsaved-changes guard | Implemented |
| Viewer | Locked PDF password unlock | Implemented |
| Annotate | Highlight/underline/strike + colours | Implemented |
| Annotate | Sticky note, ink, shapes, text box, copy selection | Implemented |
| Fill & Sign | Text, signature pad + reuse, initials, date, check/cross | Implemented |
| Fill & Sign | PDF form fields (tap field in page) | Implemented via PDFKit widget interaction — device-verify |
| Organize | Rotate/duplicate/delete/move/extract/blank/merge (extract = split) | Implemented |
| Tools | Save in place / Save a Copy / share / print | Implemented |
| Tools | Compress with before/after sizes | Implemented (image-based, documented) |
| Tools | Protect with password / remove password | Implemented (CGPDFContext encryption) |
| Tools | Export page image / export text / OCR page / info+metadata | Implemented |
| System | Always Open With / default handler | Standalone only — NOT in LiveContainer (documented, not promised in UI) |
| System | Edit existing embedded text in place | Not possible in PDFKit — text-box overlay is the tool (documented) |

## Device-Test List (inside LiveContainer, Ali's iPhone)
1. Add IPA in LiveContainer, launch, home renders with visible glass.
2. Open PDF from Files (large + small), scroll/zoom smoothness.
3. Recents reopen after killing the app; moved-file message is clean.
4. Highlight a selection; note/ink/shape/text-box placement accuracy.
5. Signature draw → place → save → reopen file elsewhere, signature present.
6. Form field fill on Sample page 3.
7. Organize: rotate/delete/merge/split; save in place vs Save a Copy.
8. Compress a scan-like PDF (size down), protect → open in Files asks
   password, unlock inside AliPDF.
9. OCR an Arabic and an English page; copy result.
10. Share/print/export from inside LiveContainer.
11. Arabic UI RTL pass; dark mode glass pass.
