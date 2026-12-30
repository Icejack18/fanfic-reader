import SwiftUI

struct ChapterScrubber: View {
    let progress: Double
    let onSeek: (Double) -> Void

    @State private var isDragging = false
    @State private var dragValue = 0.0
    private let thumbHeight: CGFloat = 40

    var body: some View {
        GeometryReader { geo in
            let travel = max(geo.size.height - thumbHeight, 1)
            let shown = min(max(isDragging ? dragValue : progress, 0), 1)

            ZStack(alignment: .topTrailing) {
                Capsule()
                    .fill(.ultraThinMaterial)
                    .overlay(Capsule().stroke(Color.secondary.opacity(0.4), lineWidth: 1))
                    .frame(width: 12)
                    .frame(maxHeight: .infinity)
                    .padding(.trailing, 6)

                Capsule()
                    .fill(Color.accentColor.opacity(isDragging ? 1 : 0.75))
                    .frame(width: 12, height: thumbHeight)
                    .padding(.trailing, 6)
                    .offset(y: shown * travel)

                if isDragging {
                    Text("\(Int(shown * 100))%")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.regularMaterial, in: Capsule())
                        .offset(x: -26, y: shown * travel + (thumbHeight - 24) / 2)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        isDragging = true
                        dragValue = min(max((value.location.y - thumbHeight / 2) / travel, 0), 1)
                        onSeek(dragValue)
                    }
                    .onEnded { _ in isDragging = false }
            )
        }
        .frame(width: 32)
    }
}
