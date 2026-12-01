import SwiftUI

// MARK: - Native macOS Window Canvas Backdrop

struct PrecisionCanvasBackdrop: View {
    var body: some View {
        AppleTokens.canvasBackground
            .ignoresSafeArea()
    }
}

// MARK: - Subtle First-Appearance Entrance (Respects Reduce Motion)

struct StaggeredEntranceModifier: ViewModifier {
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    func body(content: Content) -> some View {
        content
            .opacity(appeared || reduceMotion ? 1 : 0)
            .offset(y: appeared || reduceMotion ? 0 : 4)
            .onAppear {
                guard !appeared else { return }
                let delay = min(Double(index) * 0.018, 0.09)
                withAnimation(.easeOut(duration: 0.18).delay(delay)) {
                    appeared = true
                }
            }
    }
}

extension View {
    func staggeredEntrance(index: Int) -> some View {
        modifier(StaggeredEntranceModifier(index: index))
    }
}
