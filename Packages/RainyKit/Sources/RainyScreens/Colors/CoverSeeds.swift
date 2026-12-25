/// What a cover gives the app its colors from. The rules are the web app's.
public struct CoverSeeds: Hashable, Sendable {
    /// The color there is most of. The edges count double, because the page goes on from there.
    let main: Oklch
    /// The most vivid color that is more than a speck. nil for a cover without any.
    let vivid: Oklch?
    /// The cover in very few pixels, row by row, for the glow behind the top of its page.
    let glow: [Oklch]

    /// How many pixels the glow has on each side.
    public static let glowSide = 4

    /// Colors closer than this count as one.
    private static let sameColor = 0.09
    private static let smallestShare = 0.02
    /// Below this, a color is gray.
    static let grayChroma = 0.05

    /// - Parameters:
    ///   - pixels: Red, green, blue, and opacity, one byte each, the colors multiplied with the opacity.
    ///   - width: How many pixels are in a row. 48 are enough.
    /// - Returns: nil when there is nothing to see.
    public init?(pixels: [UInt8], width: Int) {
        let count = pixels.count / 4
        guard width > 0, count >= width else { return nil }
        let height = count / width
        let edge = max(1, min(width, height) / 8)

        var colors: [Int: ColorSum] = [:]
        var glow = [ColorSum](repeating: ColorSum(), count: Self.glowSide * Self.glowSide)
        for y in 0..<height {
            for x in 0..<width {
                let at = (y * width + x) * 4
                let opacity = pixels[at + 3]
                guard opacity >= 128 else { continue }
                func part(_ offset: Int) -> Double { min(1, Double(pixels[at + offset]) / Double(opacity)) }
                let color = CoverColor(red: part(0), green: part(1), blue: part(2))
                let seen = Oklab(color)
                let isAtEdge = x < edge || y < edge || x >= width - edge || y >= height - edge
                func step(_ part: Double) -> Int { min(15, Int(part * 16)) }
                let key = step(color.red) << 8 | step(color.green) << 4 | step(color.blue)
                colors[key, default: ColorSum()].add(seen, weight: isAtEdge ? 2 : 1)
                let cell = y * Self.glowSide / height * Self.glowSide + x * Self.glowSide / width
                glow[cell].add(seen, weight: 1)
            }
        }
        guard !colors.isEmpty else { return nil }

        // The key decides between equal weights. Otherwise, the same cover could have other colors the next time.
        let sorted = colors.sorted { ($0.value.weight, $1.key) > ($1.value.weight, $0.key) }.map(\.value)
        var groups: [ColorSum] = []
        for color in sorted {
            if let near = groups.firstIndex(where: { $0.mean.distance(to: color.mean) < Self.sameColor }) {
                groups[near].add(color.mean, weight: color.weight)
            } else {
                groups.append(color)
            }
        }
        let largest = groups.reduce(groups[0]) { $1.weight > $0.weight ? $1 : $0 }.mean
        let total = groups.reduce(0) { $0 + $1.weight }

        // Vivid counts more than much, and so does what stands out from the main color.
        var best = 0.0
        var vivid: Oklch?
        for group in groups where group.weight / total >= Self.smallestShare {
            let color = Oklch(group.mean)
            guard color.chroma >= Self.grayChroma else { continue }
            let share = (group.weight / total).squareRoot()
            let score = color.chroma * color.chroma * share * (1 + 4 * group.mean.distance(to: largest))
            if score > best { (best, vivid) = (score, color) }
        }

        let main = Oklch(largest)
        self.main = main
        self.vivid = vivid
        self.glow = glow.map { $0.weight > 0 ? Oklch($0.mean) : main }
    }

    init(main: Oklch, vivid: Oklch?, glow: [Oklch]? = nil) {
        (self.main, self.vivid) = (main, vivid)
        self.glow = glow ?? [Oklch](repeating: main, count: Self.glowSide * Self.glowSide)
    }
}
