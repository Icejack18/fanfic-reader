import SwiftUI
import ReadiumNavigator

struct SpeechSettingsView: View {
    @ObservedObject var model: ReaderModel

    var body: some View {
        NavigationStack {
            Form {
                Section("Speed") {
                    Slider(value: $model.rate, in: 0.5...2.5, step: 0.1)
                    Text(String(format: "%.1fx", model.rate))
                }
                Section("Voice") {
                    Picker("Voice", selection: $model.voiceID) {
                        Text("Default").tag(String?.none)
                        ForEach(model.availableVoices, id: \.id.rawValue) { voice in
                            Text(voice.name).tag(Optional(voice.id.rawValue))
                        }
                    }
                    .pickerStyle(.inline)
                }
            }
            .navigationTitle("Speech")
        }
        .presentationDetents([.medium])
    }
}
