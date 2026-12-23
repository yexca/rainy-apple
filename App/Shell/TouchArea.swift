import SwiftUI

extension View {
    /// Lets all of a page take touches after the window became wider. For the outermost view of a tab.
    ///
    /// When the tabs change in the update that also changes the size of the window, `UITabBarController` gives the page
    /// the new size, but leaves the view around it at the old one (iOS 26.5). Nothing is cut off, so the page looks
    /// right, but what is outside the old size, such as the buttons at the top right, does not react.
    func fillsTouchArea() -> some View {
        #if os(iOS)
        background { TouchArea().ignoresSafeArea() }
        #else
        self
        #endif
    }
}

#if os(iOS)
/// As large as the page, so it is laid out whenever the page gets another size.
private struct TouchArea: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = Probe()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}

    private final class Probe: UIView {
        override func layoutSubviews() {
            super.layoutSubviews()
            let chain = sequence(first: self as UIResponder, next: \.next)
            let controllers = chain.lazy.compactMap { $0 as? UIViewController }
            guard let page = controllers.first(where: { $0.parent is UITabBarController })?.view,
                  let around = page.superview, let container = around.superview,
                  page.frame.size == container.bounds.size, around.frame.size != page.frame.size
            else { return }
            around.frame = container.bounds
        }
    }
}
#endif
