import SwiftUI

/// Draw-a-signature pad. Strokes are stored normalized (0...1) so they can
/// be placed as a real ink annotation at any size, and saved for reuse.
struct SignaturePadView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var strokes: [[CGPoint]] = []
    @State private var current: [CGPoint] = []
    let onSave: ([[CGPoint]]) -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text("Draw your signature with your finger or Apple Pencil.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                GeometryReader { geometry in
                    ZStack {
                        RoundedRectangle(cornerRadius: 16)
                            .fill(Color(.secondarySystemBackground))
                        Canvas { context, size in
                            for stroke in strokes + [current] where stroke.count > 1 {
                                var path = Path()
                                path.move(to: CGPoint(x: stroke[0].x * size.width,
                                                      y: stroke[0].y * size.height))
                                for point in stroke.dropFirst() {
                                    path.addLine(to: CGPoint(x: point.x * size.width,
                                                             y: point.y * size.height))
                                }
                                context.stroke(path, with: .color(.primary),
                                               style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                            }
                        }
                        VStack {
                            Spacer()
                            Divider().padding(.horizontal, 24).padding(.bottom, 36)
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let point = CGPoint(
                                    x: min(max(value.location.x / max(geometry.size.width, 1), 0), 1),
                                    y: min(max(value.location.y / max(geometry.size.height, 1), 0), 1))
                                current.append(point)
                            }
                            .onEnded { _ in
                                if current.count > 1 { strokes.append(current) }
                                current = []
                            }
                    )
                }
                .frame(height: 240)
                HStack {
                    Button("Clear", role: .destructive) {
                        strokes = []
                        current = []
                    }
                    .disabled(strokes.isEmpty && current.isEmpty)
                    Spacer()
                    Button("Use Signature") {
                        onSave(strokes)
                        dismiss()
                    }
                    .buttonStyle(.glass)
                    .tint(.red)
                    .disabled(strokes.isEmpty)
                }
            }
            .padding(20)
            .navigationTitle("Signature")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Persists the saved signature strokes (normalized points) in UserDefaults.
enum SignatureStore {
    private static let key = "alipdf.signature.v1"

    static func save(_ strokes: [[CGPoint]]) {
        let encoded = strokes.map { $0.map { [Double($0.x), Double($0.y)] } }
        if let data = try? JSONEncoder().encode(encoded) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    static func load() -> [[CGPoint]]? {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([[[Double]]].self, from: data),
              !decoded.isEmpty else { return nil }
        let strokes = decoded.map { stroke in
            stroke.compactMap { point -> CGPoint? in
                guard point.count >= 2 else { return nil }
                return CGPoint(x: point[0], y: point[1])
            }
        }.filter { $0.count > 1 }
        return strokes.isEmpty ? nil : strokes
    }
}
