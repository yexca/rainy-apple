import Foundation

extension ClosedRange<Int> {
    /// These years, as a filter: one of them, or a decade. A year has no separators.
    var title: String {
        count == 1 ? String(lowerBound) : String(localized: "\(String(lowerBound))s")
    }
}
