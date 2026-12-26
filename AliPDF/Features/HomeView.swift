import PDFKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("alipdf.tipDismissed") private var tipDismissed = false

    private enum ImportKind { case pdf, images }
    private enum HomeSheet: Identifiable {
        case settings
        var id: String { String(describing: self) }
    }
    private enum SortKind: String, CaseIterable {
        case recent, name
        var title: LocalizedStringKey { self == .recent ? "Recent" : "Name" }
    }

    @State private var importKind: ImportKind?
    @State private var sheet: HomeSheet?
    @State private var searchText = ""
    @State private var sortKind: SortKind = .recent

    private var visibleRecents: [RecentItem] {
        var items = model.recents.items
        if !searchText.isEmpty {
            items = items.filter { $0.title.localizedCaseInsensitiveContains(searchText) }
        }
        switch sortKind {
        case .recent: items.sort { $0.date > $1.date }
        case .name: items.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        }
        return items
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AmbientBackdrop()
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        actions
                        if !tipDismissed && model.recents.items.isEmpty { defaultTip }
                        recentsSection
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 32)
                }
            }
            .navigationTitle("AliPDF")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "gearshape") { sheet = .settings }
                        .accessibilityIdentifier("home.settings")
                }
            }
            .searchable(text: $searchText, prompt: Text("Search recents"))
        }
        // Exactly ONE fileImporter and ONE sheet on this view (AliPlay lesson).
        .fileImporter(isPresented: Binding(
            get: { importKind != nil },
            set: { if !$0 { importKind = nil } }
        ), allowedContentTypes: importKind == .images ? [.image] : [.pdf],
           allowsMultipleSelection: importKind == .images) { result in
            handleImport(result)
        }
        .sheet(item: $sheet) { item in
            switch item {
            case .settings: SettingsView()
            }
        }
    }

    private var actions: some View {
        VStack(spacing: 12) {
            Button {
                importKind = .pdf
            } label: {
                Label("Open PDF", systemImage: "doc.viewfinder")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.glass)
            .tint(.red)
            .accessibilityIdentifier("home.openPDF")

            HStack(spacing: 12) {
                actionCard(title: "Blank PDF", systemImage: "doc.badge.plus") {
                    model.open(document: PDFEngine.blankDocument(),
                               title: String(localized: "Untitled"), created: true)
                }
                actionCard(title: "From Images", systemImage: "photo.on.rectangle.angled") {
                    importKind = .images
                }
                if model.recents.items.isEmpty {
                    actionCard(title: "Sample", systemImage: "sparkles") {
                        model.openSample()
                    }
                }
            }
        }
    }

    private func actionCard(title: LocalizedStringKey, systemImage: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: systemImage)
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glassCard(cornerRadius: 18)
        .accessibilityLabel(Text(title))
    }

    private var defaultTip: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "checkmark.seal.fill")
                .foregroundStyle(Color.accentColor)
                .font(.title3)
            VStack(alignment: .leading, spacing: 4) {
                Text("Opening PDFs in AliPDF")
                    .font(.subheadline.weight(.semibold))
                Text("Tap Open PDF and pick a file from Files. It opens right here, and Recents keeps it one tap away next time.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Dismiss", systemImage: "xmark") { tipDismissed = true }
                .labelStyle(.iconOnly)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .glassCard(cornerRadius: 18)
    }

    @ViewBuilder
    private var recentsSection: some View {
        HStack {
            Text("Recents")
                .font(.headline)
            Spacer()
            if model.recents.items.count > 6 {
                Menu {
                    ForEach(SortKind.allCases, id: \.self) { kind in
                        Button {
                            sortKind = kind
                        } label: {
                            if kind == sortKind {
                                Label(kind.title, systemImage: "checkmark")
                            } else {
                                Text(kind.title)
                            }
                        }
                    }
                } label: {
                    Label("Sort", systemImage: "arrow.up.arrow.down")
                        .font(.caption.weight(.semibold))
                }
            }
        }

        if visibleRecents.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "tray")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text(model.recents.items.isEmpty ? "No recent PDFs yet" : "No matches")
                    .font(.subheadline.weight(.medium))
                Text(model.recents.items.isEmpty
                     ? "Open a PDF from Files and it will appear here."
                     : "Try a different search.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 36)
            .glassCard(cornerRadius: 18)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 14) {
                ForEach(visibleRecents) { item in
                    recentCard(item)
                }
            }
        }
    }

    private func recentCard(_ item: RecentItem) -> some View {
        Button {
            if let url = model.recents.resolve(item) {
                model.open(url: url)
            } else {
                model.errorMessage = String(localized: "This file could not be found. It may have been moved or deleted.")
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                if let data = item.thumbnail, let image = UIImage(data: data) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 150)
                        .frame(maxWidth: .infinity)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                } else {
                    Image(systemName: "doc.richtext")
                        .font(.largeTitle)
                        .foregroundStyle(Color.accentColor)
                        .frame(height: 150)
                        .frame(maxWidth: .infinity)
                }
                Text(item.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text("\(item.pageCount) pages")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glassCard(cornerRadius: 18)
        .contextMenu {
            Button("Remove from Recents", systemImage: "trash", role: .destructive) {
                model.recents.remove(item)
            }
        }
        .accessibilityLabel(Text(item.title))
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        let kind = importKind
        importKind = nil
        if case .failure = result {
            model.errorMessage = String(localized: "That file could not be opened.")
            return
        }
        guard case .success(let urls) = result, let first = urls.first else { return }
        switch kind {
        case .pdf:
            model.open(url: first)
        case .images:
            var images: [UIImage] = []
            for url in urls {
                let accessing = url.startAccessingSecurityScopedResource()
                if let data = try? Data(contentsOf: url), let image = UIImage(data: data) {
                    images.append(image)
                }
                if accessing { url.stopAccessingSecurityScopedResource() }
            }
            if images.isEmpty {
                model.errorMessage = String(localized: "Those images could not be opened.")
            } else {
                model.open(document: PDFEngine.document(fromImages: images),
                           title: String(localized: "Images PDF"), created: true)
            }
        case nil:
            break
        }
    }
}

