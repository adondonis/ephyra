import SwiftUI

/// Expands a minimized tab bar with the system's own animation, wherever the page is scrolled to.
///
/// UIKit has no public way to do this: it expands the bar only at the top of a page or by a tap, and turning
/// minimizing off makes it jump. So this uses what UIKit itself does before a tap on the status bar scrolls to the top.
/// That is not public API and can change with any version of iOS, so every step is checked first.
/// The approach comes from https://github.com/hzblj/kara-ui/pull/100.
@MainActor
enum TabBarExpansion {
    private typealias WillScrollToTop = @convention(c) (AnyObject, Selector, UIScrollView) -> Bool

    private static let willScrollToTop = NSSelectorFromString("_observeScrollViewWillScrollToTop:")

    /// Returns false if this version of iOS works differently.
    static func expand(_ controller: UITabBarController) -> Bool {
        guard let variable = class_getInstanceVariable(UITabBar.self, "_visualProvider"),
              let provider = object_getIvar(controller.tabBar, variable),
              let interaction = value(named: "scrollAwayInteraction", in: provider) as? NSObject,
              interaction.responds(to: willScrollToTop),
              let scrollView = value(named: "contentScrollView", in: interaction) as? UIScrollView
                ?? controller.selectedViewController?.viewIfLoaded.flatMap(pageScrollView)
        else { return false }

        // From 0, expanded, to 1, minimized.
        let progress = value(named: "progress", in: interaction)
        if progress as? CGFloat == 0 || progress as? Double == 0 { return true }

        let implementation = unsafeBitCast(interaction.method(for: willScrollToTop), to: WillScrollToTop.self)
        _ = implementation(interaction, willScrollToTop, scrollView)
        return true
    }

    /// Reads a stored property, also one of a superclass.
    private static func value(named name: String, in object: Any) -> Any? {
        var mirror: Mirror? = Mirror(reflecting: object)
        while let current = mirror {
            if let child = current.children.first(where: { $0.label == name }) { return child.value }
            mirror = current.superclassMirror
        }
        return nil
    }

    /// The outermost scroll view that is taller than the screen. Shelves are inside of it.
    private static func pageScrollView(in root: UIView) -> UIScrollView? {
        var views = [root]
        while !views.isEmpty {
            if let found = views.lazy.compactMap({ $0 as? UIScrollView })
                .first(where: { !$0.isHidden && $0.contentSize.height > $0.bounds.height }) { return found }
            views = views.flatMap(\.subviews)
        }
        return nil
    }
}
