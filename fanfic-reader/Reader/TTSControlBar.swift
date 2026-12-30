import SwiftUI

struct TTSControlBar: View {
    @ObservedObject var model: ReaderModel

    var body: some View {
        HStack(spacing: 24) {
            Button { model.skipPrevious() } label: { Image(systemName: "backward.fill") }
            Button { Task { await model.toggleSpeech() } } label: {
                Image(systemName: model.isSpeaking ? "pause.fill" : "play.fill")
                    .font(.title2)
            }
            Button { model.skipNext() } label: { Image(systemName: "forward.fill") }
            Button { model.stopSpeech() } label: { Image(systemName: "stop.fill") }
        }
        .font(.title3)
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
        .background(.regularMaterial, in: Capsule())
        .shadow(radius: 4)
    }
}
