# AliPDF

A light, fast, private PDF app for iPhone and iPad with Premium-level tools —
annotate, fill & sign, organize pages, merge/split, compress, protect,
search, outline, OCR, export, share and print — in a clean Liquid Glass
interface with smooth animation. Native SwiftUI + PDFKit, zero external
dependencies, no accounts, ads, analytics or servers. Everything stays on
the device.

## Install (LiveContainer)

AliPDF is built to run as a **guest app inside LiveContainer** — no extra
free-signing slot needed.

1. Download the `AliPDF-unsigned-ipa` artifact from the GitHub Actions run
   and unzip it to get `AliPDF-unsigned.ipa`.
2. Open **LiveContainer** on the iPhone.
3. Add the IPA inside LiveContainer (Apps → + → select `AliPDF-unsigned.ipa`
   from Files), let it install, then launch AliPDF from LiveContainer.
4. Inside AliPDF, tap **Open PDF** and pick any PDF from Files. Recents
   keeps it one tap away next time.

Because a LiveContainer guest app is not registered system-wide, iOS cannot
make AliPDF the default PDF app and PDFs cannot open into it directly from
Files — opening from inside AliPDF (Open PDF + Recents) is the way in, and
the UI says so honestly. The document-type registration is kept in the
bundle, so if AliPDF is ever installed standalone (SideStore), Always Open
With will work then.

## Features

- **Home:** Recents with thumbnails, search and sort; Open PDF in place from
  Files (security-scoped, no sandbox copy); Blank PDF; PDF from images;
  bundled Sample.
- **Viewer:** continuous/single/horizontal display, smooth zoom, page
  indicator + go-to-page, text selection/copy, full-text search with result count and next/previous, outline/bookmarks, thumbnails grid, annotations list, dark
  background, undo.
- **Annotate:** highlight/underline/strikethrough on selection with colours,
  sticky notes, freehand ink, rectangle/circle/line/arrow, text box,
  delete annotations.
- **Fill & Sign:** tap-to-place text, draw-and-save signature (placed as a
  real ink annotation), initials, date, check/cross; PDF form fields are
  fillable by tapping them in the page.
- **Organize:** select pages, rotate, duplicate, delete, move, extract,
  insert blank, merge another PDF (extracting selected pages is the split).
- **Tools:** save in place or Save a Copy, share, print, document info +
  metadata editing, compress (image-based, before/after sizes, honest
  trade-off note), protect with password (real encryption), remove
  password, export page as PNG image, export text, OCR current page
  (Vision) with copy.
- **Languages:** English + Arabic (RTL), appearance and display settings.

## Honest limits

- Editing existing embedded PDF text in place is not a PDFKit capability;
  the text box / Fill & Sign overlay is the real tool (same as most mobile
  editors' fill mode).
- Compress re-renders pages as images: best for scans/photos; text in the
  compressed copy is no longer selectable. The app shows before/after sizes
  and warns when compression would not help. Original is never overwritten.
- OCR recognizes text on the current page for copying; it does not add a
  hidden searchable text layer to the file.
- Inside LiveContainer there is no system default-handler registration
  (see Install above).

## Build

XcodeGen (`project.yml`) is the source of truth. CI
(`.github/workflows/build-ios.yml`, macos-26-intel) builds the unsigned
arm64 Release IPA, verifies it (`Scripts/verify-ipa.sh`, 40 MB budget),
runs unit + UI tests on iPhone and iPad simulators, and uploads the IPA
plus UI screenshots as artifacts.

Bundle ID: `com.ali.alipdf` (immutable). Minimum iOS 26.0. Universal
iPhone + iPad. No paid entitlements, extensions, widgets or app groups —
the unsigned IPA is resignable by LiveContainer/SideStore with a free
Apple ID.
