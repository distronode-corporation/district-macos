import AppKit

/// Scrolling a drawn window to its end, for ``ScreenSnapshotCase/assertView`` with
/// `scrolledToEnd` (#134).
extension ScreenSnapshotCase {
    /// Scroll every scroll view under `root` that holds more than it shows to its end (the
    /// bottom of its content), and return those scroll views.
    ///
    /// ⚠️ THE SAME TEST FOR "AT THE END" AS `testAThreadOpensAtItsNewestMessage`, for a flipped
    /// document (SwiftUI's) and an unflipped one.
    static func scrollToEnd(in root: NSView) -> [NSScrollView] {
        let overflowing = Self.allScrollViews(in: root).filter { scroll in
            (scroll.documentView?.bounds.height ?? 0) > scroll.contentView.bounds.height + 1
        }
        for scroll in overflowing {
            guard let document = scroll.documentView else { continue }
            let clip = scroll.contentView
            let end = document.isFlipped ? document.bounds.maxY - clip.bounds.height : document.bounds.minY
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: end))
            scroll.reflectScrolledClipView(clip)
        }
        root.layoutSubtreeIfNeeded()
        return overflowing
    }

    static func isAtEnd(_ scroll: NSScrollView) -> Bool {
        guard let document = scroll.documentView else { return false }
        let visible = scroll.contentView.documentVisibleRect
        return document.isFlipped
            ? visible.maxY >= document.bounds.maxY - 1
            : visible.minY <= document.bounds.minY + 1
    }

    static func allScrollViews(in view: NSView) -> [NSScrollView] {
        let own = (view as? NSScrollView).map { [$0] } ?? []
        return own + view.subviews.flatMap { allScrollViews(in: $0) }
    }
}
