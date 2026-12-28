import RainyPlayer
import SwiftUI

struct QualityPicker: View {
    let title: LocalizedStringResource
    @Binding var quality: StreamQuality

    var body: some View {
        Picker(selection: $quality) {
            ForEach(StreamQuality.allCases, id: \.self) { quality in
                if let limit = quality.bitrateLimit {
                    Text("\(limit) kbps").tag(quality)
                } else {
                    Text("Original").tag(quality)
                }
            }
        } label: {
            Text(title)
        }
        .quietValue()
    }
}
