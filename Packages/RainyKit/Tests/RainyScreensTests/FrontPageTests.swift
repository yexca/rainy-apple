import RainyModel
import RainyScreens
import Testing

@MainActor
struct FrontPageTests {
    private let front = FrontPage()

    @Test func isThePageOpenedLast() {
        front.appeared(1, nil, isFirst: true)
        #expect(front.page == nil)
        front.appeared(2, .album("a"), isFirst: false)
        front.appeared(3, .artist("b"), isFirst: false)
        #expect(front.page == .artist("b"))
    }

    @Test func isThePageBelowWhenTheListenerGoesBack() {
        front.appeared(1, .section(.albums), isFirst: true)
        front.appeared(2, .album("a"), isFirst: false)
        front.appeared(3, .album("a"), isFirst: false)
        front.disappeared(3)
        #expect(front.page == .album("a"))
        front.disappeared(2)
        #expect(front.page == .section(.albums))
    }

    @Test func aCoveredPageMayAlsoGoAndComeAgain() {
        front.appeared(1, nil, isFirst: true)
        front.appeared(2, .album("a"), isFirst: false)
        front.appeared(3, .artist("b"), isFirst: false)
        front.disappeared(2)
        #expect(front.page == .artist("b"))
        front.appeared(2, .album("a"), isFirst: false)
        front.disappeared(3)
        #expect(front.page == .album("a"))
        // Or it says that it is there while the one above has not gone yet.
        front.appeared(4, .artist("c"), isFirst: false)
        front.appeared(2, .album("a"), isFirst: false)
        #expect(front.page == .album("a"))
    }

    @Test func anotherPlaceBeginsAnew() {
        front.appeared(1, .section(.albums), isFirst: true)
        front.appeared(2, .album("a"), isFirst: false)
        front.appeared(3, .section(.songs), isFirst: true)
        #expect(front.page == .section(.songs))
        // The pages of the place before go when the new one is there already.
        front.disappeared(2)
        front.disappeared(1)
        #expect(front.page == .section(.songs))
    }
}
