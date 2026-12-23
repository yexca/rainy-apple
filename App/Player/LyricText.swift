import RainyScreens
import SwiftUI

/// Text in the letters of its own language: the same Chinese character is drawn differently in Japanese.
struct LyricText: View {
    let text: String

    var body: some View {
        if let language = LyricSheet.Line.language(of: text) {
            Text(text).typesettingLanguage(Locale.Language(identifier: language))
        } else {
            Text(text)
        }
    }
}
