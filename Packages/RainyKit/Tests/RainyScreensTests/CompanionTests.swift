import Foundation
import Testing
@testable import RainyScreens

@MainActor
struct CompanionTests {
    private let companion = Companion()
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    /// Numbers that repeat, so that a test sees the same each time.
    private struct Dice: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state
        }
    }

    // MARK: What she does

    @Test func sheListensWhileSomethingPlays() {
        companion.follow(isPlaying: true, at: start)
        #expect(companion.pose == .listening)
        // However long that is.
        #expect(companion.nextChange == nil)
        companion.update(at: start + 86_400)
        #expect(companion.pose == .listening)
    }

    @Test func sheWavesAndFallsAsleepAfterTwoMinutes() {
        companion.follow(isPlaying: true, at: start)
        companion.follow(isPlaying: false, at: start + 60)
        #expect(companion.pose == .waving)
        #expect(companion.nextChange == start + 180)
        companion.update(at: start + 179)
        #expect(companion.pose == .waving)
        companion.update(at: start + 180)
        #expect(companion.pose == .asleep)
        #expect(companion.nextChange == nil)
    }

    @Test func musicWakesHerAndTheTwoMinutesBeginAnew() {
        companion.follow(isPlaying: false, at: start)
        companion.update(at: start + 500)
        #expect(companion.pose == .asleep)
        companion.follow(isPlaying: true, at: start + 501)
        #expect(companion.pose == .listening)
        companion.follow(isPlaying: false, at: start + 600)
        #expect(companion.pose == .waving)
        #expect(companion.nextChange == start + 720)
    }

    /// The window tells her again whenever its views are new.
    @Test func hearingTheSameAgainDoesNotKeepHerAwake() {
        companion.follow(isPlaying: false, at: start)
        companion.follow(isPlaying: false, at: start + 100)
        #expect(companion.nextChange == start + 120)
        companion.follow(isPlaying: false, at: start + 130)
        #expect(companion.pose == .asleep)
        companion.follow(isPlaying: false, at: start + 140)
        #expect(companion.pose == .asleep)
    }

    // MARK: What she says

    @Test func sheSaysWhatSheListensTo() {
        companion.follow(isPlaying: true, at: start)
        companion.speak(about: "Rain", hasSpaceKey: true, at: start)
        #expect(companion.line == .listening(title: "Rain"))
    }

    @Test func aLineIsThereForAMoment() {
        companion.follow(isPlaying: true, at: start)
        companion.speak(about: "Rain", hasSpaceKey: true, at: start)
        #expect(companion.nextChange == start + 4)
        companion.update(at: start + 3.9)
        #expect(companion.line != nil)
        // Another tap gives it the whole time again.
        companion.speak(about: "Rain", hasSpaceKey: true, at: start + 3.9)
        companion.update(at: start + 4)
        #expect(companion.line != nil)
        companion.update(at: start + 7.9)
        #expect(companion.line == nil)
        #expect(companion.nextChange == nil)
    }

    @Test func aLineDoesNotKeepHerAwake() {
        companion.follow(isPlaying: false, at: start)
        companion.speak(about: nil, hasSpaceKey: true, at: start + 118)
        #expect(companion.nextChange == start + 120)
        companion.update(at: start + 120)
        #expect(companion.pose == .asleep)
        #expect(companion.line != nil)
        #expect(companion.nextChange == start + 122)
    }

    @Test func sheTalksInHerSleep() {
        companion.follow(isPlaying: false, at: start)
        // Nobody has told her that the time is over.
        companion.speak(about: "Rain", hasSpaceKey: true, at: start + 200)
        #expect(companion.line == .asleep)
        #expect(companion.pose == .asleep)
    }

    private func lines(about title: String?, hasSpaceKey: Bool) -> Set<String> {
        var dice = Dice(state: 7)
        companion.follow(isPlaying: false, at: start)
        return Set((0..<100).map { _ in
            companion.speak(about: title, hasSpaceKey: hasSpaceKey, at: start, using: &dice)
            return "\(companion.line!)"
        })
    }

    @Test func sheNamesTheKeyOnlyWhereItPlaysSomething() {
        let always: Set = ["whatToPlay", "rainyDays", "yourLibrary"]
        #expect(lines(about: "Rain", hasSpaceKey: true) == always.union(["spaceKey"]))
        #expect(lines(about: "Rain", hasSpaceKey: false) == always)
        #expect(lines(about: nil, hasSpaceKey: true) == always)
    }

    @Test func sheDoesNotSayTheSameTwiceInARow() {
        companion.follow(isPlaying: false, at: start)
        var last: Companion.Line?
        for _ in 0..<50 {
            companion.speak(about: nil, hasSpaceKey: false, at: start)
            #expect(companion.line != last)
            last = companion.line
        }
    }
}
