import SwiftUI

@main
struct AliPDFApp: App {
    @State private var model = AppModel()
    @AppStorage("alipdf.appearance") private var appearance = "system"

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(appearance == "dark" ? .dark
                                      : appearance == "light" ? .light : nil)
                .onOpenURL { url in
                    // Cold/warm launch from Files: straight into the viewer.
                    model.open(url: url)
                }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if let session = model.session {
                ViewerView(session: session)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                HomeView()
                    .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.35), value: model.session != nil)
        .alert("AliPDF", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}
