import AppKit
import Vision
@testable import DistrictMac

/// Scrolling a drawn window to one line of text, for ``ScreenSnapshotCase/assertView`` with
/// `scrolledTo` (#171).
///
/// ⚠️ FOUND BY READING THE DRAWING, NOT THROUGH ACCESSIBILITY: SwiftUI draws text into its
/// hosting view, so there is no `NSView` per line, and in a unit test it builds no
/// accessibility element for a hosting view at all (`MacLiveTranscriptViewTests`). Each
/// scroll view's whole content is drawn and the line is located in it by text recognition.
extension ScreenSnapshotCase {
    /// Scroll the scroll view whose content draws `text` just far enough to show that line,
    /// with a gutter's margin, and return the line's frame in that content. Nil when no scroll
    /// view draws it.
    @discardableResult
    static func scrollIntoView(reading text: String, in root: NSView) -> (NSScrollView, NSRect)? {
        for scroll in allScrollViews(in: root) {
            guard let document = scroll.documentView,
                  let rect = frame(of: text, in: document)
            else { continue }
            document.scrollToVisible(rect.insetBy(dx: 0, dy: -DistrictSpacing.gutter))
            scroll.reflectScrolledClipView(scroll.contentView)
            root.layoutSubtreeIfNeeded()
            return (scroll, rect)
        }
        return nil
    }

    /// True when the line at `rect` (in `scroll`'s content) is wholly inside its visible part.
    static func isInView(_ rect: NSRect, of scroll: NSScrollView) -> Bool {
        scroll.contentView.documentVisibleRect.contains(rect)
    }

    /// The frame, in `document`'s coordinates, of the first line drawn there that reads
    /// `text`, ignoring case and spacing.
    static func frame(of text: String, in document: NSView) -> NSRect? {
        let bounds = document.bounds
        guard bounds.width >= 1, bounds.height >= 1,
              let bitmap = document.bitmapImageRepForCachingDisplay(in: bounds)
        else { return nil }
        document.cacheDisplay(in: bounds, to: bitmap)
        guard let image = bitmap.cgImage else { return nil }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try? VNImageRequestHandler(cgImage: image).perform([request])
        let wanted = normalized(text)
        guard let line = (request.results ?? []).first(where: { observation in
            observation.topCandidates(1).first.map { normalized($0.string) == wanted } ?? false
        }) else { return nil }
        // Vision's box is normalised with its origin at the bottom left.
        let box = line.boundingBox
        let height = box.height * bounds.height
        let fromBottom = box.minY * bounds.height
        let minY = document.isFlipped ? bounds.maxY - fromBottom - height : bounds.minY + fromBottom
        let width = box.width * bounds.width
        return NSRect(x: bounds.minX + box.minX * bounds.width, y: minY, width: width, height: height)
    }

    private static func normalized(_ text: String) -> String {
        text.lowercased().filter { !$0.isWhitespace }
    }
}
