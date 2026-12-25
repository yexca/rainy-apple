import RainyScreens
import SwiftUI

/// The mascot in the corner of a page. A tap makes her say something.
struct CompanionView: View {
    let companion: Companion
    @Environment(AppModel.self) private var app
    @Environment(Account.self) private var account
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    static let height = 120.0
    /// Some poses are wider and reach further to the left.
    private static let size = CGSize(width: height * 1.03, height: height)

    var body: some View {
        Button(action: speak) {
            ZStack(alignment: .bottomTrailing) {
                CompanionPicture(pose: companion.pose)
                    .id(companion.pose)
                    .transition(.opacity)
            }
            .animation(.easeInOut(duration: 0.5), value: companion.pose)
            .frame(width: Self.size.width, height: Self.size.height, alignment: .bottomTrailing)
            .contentShape(CompanionOutline())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Hide the Mascot", systemImage: "eye.slash", action: hide)
        }
        .accessibilityLabel("Rainy’s mascot — say hi")
        .accessibilityAction(named: "Hide the Mascot", hide)
        .overlay(alignment: .topTrailing) {
            ZStack(alignment: .bottomTrailing) {
                if let line = companion.line {
                    CompanionBubble(text: line.text)
                        .transition(reducesMotion ? .opacity : .opacity.combined(with: .offset(y: 6)))
                }
            }
            .animation(.easeOut(duration: 0.2), value: companion.line)
            .alignmentGuide(.top) { $0[.bottom] + 4 }
            .allowsHitTesting(false)
            // VoiceOver reads it out when she says it.
            .accessibilityHidden(true)
        }
    }

    private func speak() {
        #if os(macOS)
        let hasSpaceKey = true
        #else
        let hasSpaceKey = false
        #endif
        companion.speak(about: account.player.current?.title, hasSpaceKey: hasSpaceKey, at: .now)
        if let line = companion.line {
            AccessibilityNotification.Announcement(String(localized: line.text)).post()
        }
    }

    private func hide() {
        app.mascot.showsCompanion = false
        account.companionWasHidden()
    }
}

private struct CompanionPicture: View {
    let pose: Companion.Pose
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.scenePhase) private var phase
    @State private var start = Date.now

    /// Nobody needs to see it behind other windows, where music plays for hours.
    private var sways: Bool { pose == .listening && !reducesMotion && phase == .active }

    private var picture: ImageResource {
        switch pose {
        case .waving: .Mascot.waving
        case .listening: .Mascot.listening
        case .asleep: .Mascot.asleep
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !sways)) { context in
            // To the right and back in 2.4 seconds, starting upright.
            let swing = sways ? sin(context.date.timeIntervalSince(start) / 2.4 * 2 * .pi) : 0
            MascotPicture(picture)
                .frame(height: CompanionView.height)
                .rotationEffect(.degrees(swing * 1.5), anchor: .bottom)
        }
        // Does not make room for the wider poses.
        .fixedSize()
        .onChange(of: sways) { start = .now }
    }
}

private struct CompanionBubble: View {
    let text: LocalizedStringResource

    var body: some View {
        // The note at the end does not stand on a line of its own.
        Text(String(localized: text).replacing(" ♪", with: "\u{A0}♪"))
            .font(.callout)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .glassEffect(in: .rect(cornerRadius: 16))
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: 240, alignment: .trailing)
    }
}

/// Around her head and shoulders in every pose. What is beside her belongs to the page.
private nonisolated struct CompanionOutline: Shape {
    private static let corners = [
        (0.15, 0.0), (0.7, 0.0), (0.9, 0.2), (1.0, 0.65), (1.0, 1.0), (0.0, 1.0), (0.0, 0.25),
    ]

    func path(in rect: CGRect) -> Path {
        Path {
            $0.addLines(Self.corners.map { x, y in
                CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
            })
            $0.closeSubpath()
        }
    }
}
