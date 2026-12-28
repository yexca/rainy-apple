/// Ten years to narrow down a list to, with the ones of them that the library can have.
public struct Decade: Hashable, Identifiable, Sendable {
    /// As in 1990.
    public let start: Int
    /// The latest one first.
    public let years: [Int]

    public var id: Int { start }
    /// All ten, also those the library has nothing from: it may get something.
    public var range: ClosedRange<Int> { start...(start + 9) }

    /// Tags have years that are none. One of them would make a menu of a hundred decades.
    static let sensible = 1900...2099

    /// The latest one first; none when there is only one year, which leaves nothing to choose.
    static func all(from first: Int, to last: Int) -> [Decade] {
        guard first < last else { return [] }
        return stride(from: last - last % 10, through: first - first % 10, by: -10).map { start in
            Decade(start: start, years: (max(first, start)...min(last, start + 9)).reversed())
        }
    }
}
