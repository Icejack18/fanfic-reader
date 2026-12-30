import SwiftUI

struct GeneratedCover: View {
    let title: String
    let author: String

    private var hue: Double {
        var hash: UInt32 = 5381
        for scalar in title.unicodeScalars { hash = hash &* 33 &+ scalar.value }
        return Double(hash % 360) / 360
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hue: hue, saturation: 0.55, brightness: 0.45),
                         Color(hue: (hue + 0.08).truncatingRemainder(dividingBy: 1),
                               saturation: 0.65, brightness: 0.25)],
                startPoint: .top, endPoint: .bottom)
            VStack(spacing: 16) {
                Text(title)
                    .font(.system(size: 38, weight: .bold, design: .serif))
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.5)
                Rectangle().frame(width: 70, height: 2)
                Text(author)
                    .font(.system(size: 24, design: .serif))
            }
            .foregroundStyle(.white)
            .padding(36)
        }
        .frame(width: 400, height: 600)
    }
}

enum CoverGenerator {
    @MainActor
    static func makeCover(title: String, author: String) -> String? {
        let renderer = ImageRenderer(content: GeneratedCover(title: title, author: author))
        renderer.scale = 2
        guard let data = renderer.uiImage?.jpegData(compressionQuality: 0.85) else { return nil }
        let name = "\(UUID().uuidString).jpg"
        do {
            try data.write(to: Book.coversFolder.appendingPathComponent(name))
            return name
        } catch { return nil }
    }
}
