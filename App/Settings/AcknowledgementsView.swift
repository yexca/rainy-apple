import SwiftUI

/// The licenses of what is part of the app. They ask to come with every copy, word for word.
struct AcknowledgementsView: View {
    private static let license = Bundle.main.url(forResource: "grdb-license", withExtension: "txt")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(verbatim: "GRDB.swift")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: Self.license)
                    .font(.footnote)
                    .foregroundStyle(.quiet)
                    .textSelection(.enabled)
            }
            .frame(maxWidth: 640, alignment: .leading)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Acknowledgements")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}
