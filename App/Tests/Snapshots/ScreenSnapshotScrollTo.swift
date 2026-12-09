import AppKit
@testable import DistrictMac
import SwiftUI

/// Scrolling a drawn window to its refusal line, for ``ScreenSnapshotCase/assertView`` with
/// `scrolledToRefusal` (#171).
///
/// ⚠️ FOUND IN THE DRAWING, BY ITS INK: SwiftUI draws text into its hosting view, so there is
/// no `NSView` per line, and in a unit test it builds no accessibility element for a hosting
/// view at all (`MacLiveTranscriptViewTests`). Text recognition found the line on the iMac and
/// nothing on CI's runner, so the line is found by the colour a refusal is drawn in, the
/// palette's destructive (`SchedulingWriteRejection`), which nothing else on such a form uses.
///
/// ⚠️ PAGED THROUGH THE WINDOW, NOT DRAWN FROM THE DOCUMENT: each page is drawn the way the
/// harness draws its images, so the search sees exactly what an image would.
extension ScreenSnapshotCase {
    /// Scroll the first scroll view whose content draws a refusal line, half a page at a time
    /// from its top, to the first page that shows the line with a gutter's margin, and return
    /// the line's frame in that content. Nil when no page of any scroll view draws one.
    static func scrollToRefusal(in root: NSView) -> (NSScrollView, NSRect)? {
        for scroll in allScrollViews(in: root) {
            guard let document = scroll.documentView else { continue }
            let clip = scroll.contentView
            let overflow = max(0, document.bounds.height - clip.bounds.height)
            let step = max(1, clip.bounds.height / 2)
            for offset in Array(stride(from: 0, to: overflow, by: step)) + [overflow] {
                let top = document.isFlipped
                    ? document.bounds.minY + offset
                    : document.bounds.maxY - clip.bounds.height - offset
                clip.scroll(to: NSPoint(x: clip.bounds.minX, y: top))
                scroll.reflectScrolledClipView(clip)
                root.layoutSubtreeIfNeeded()
                let visible = root.convert(clip.bounds, from: clip)
                guard let found = refusalRect(in: root, within: visible) else { continue }
                let line = document.convert(found, from: root)
                document.scrollToVisible(line.insetBy(dx: 0, dy: -DistrictSpacing.gutter))
                scroll.reflectScrolledClipView(clip)
                root.layoutSubtreeIfNeeded()
                return (scroll, line)
            }
        }
        return nil
    }

    /// True when the line at `rect` (in `scroll`'s content) is wholly inside its visible part.
    static func isInView(_ rect: NSRect, of scroll: NSScrollView) -> Bool {
        scroll.contentView.documentVisibleRect.contains(rect)
    }

    /// The rows of `root`'s drawing, inside `area`, that hold the destructive ink, as one rect
    /// in `root`'s coordinates spanning `area`'s width. Nil when too few pixels hold it
    /// to be a line of text.
    static func refusalRect(in root: NSView, within area: NSRect) -> NSRect? {
        let bounds = root.bounds
        guard let bitmap = drawing(of: root) else { return nil }
        let ink = inkAsDrawn
        var rows: [Int] = []
        var inked = 0
        for row in 0 ..< bitmap.pixelsHigh {
            // Row 0 of a bitmap is its top edge.
            let middle = root.isFlipped ? CGFloat(row) + 0.5 : bounds.height - CGFloat(row) - 0.5
            guard middle > area.minY, middle < area.maxY else { continue }
            var count = 0
            for column in 0 ..< bitmap.pixelsWide {
                var pixel = [Int](repeating: 0, count: 4)
                bitmap.getPixel(&pixel, atX: column, y: row)
                if isInk(pixel, ink) {
                    count += 1
                }
            }
            if count > 0 {
                rows.append(row)
                inked += count
            }
        }
        // The first line only: a second refusal further down is not this one's height.
        guard inked >= minimumInk, let top = rows.first else { return nil }
        let bottom = zip(rows, rows.dropFirst()).first { $1 - $0 > 3 }?.0 ?? rows[rows.count - 1]
        let height = CGFloat(bottom - top + 1)
        let minY = root.isFlipped ? CGFloat(top) : bounds.height - CGFloat(bottom) - 1
        return NSRect(x: area.minX, y: minY, width: area.width, height: height)
    }

    /// Fewer pixels of the ink than this is a stray edge, not a line of text. Only a glyph's
    /// core is drawn in the ink itself, a few pixels per letter at the caption size.
    private static let minimumInk = 10

    /// The light palette's `destructive` (#B4022D) as this machine draws it into the same kind
    /// of bitmap: a swatch of it, drawn and read back.
    ///
    /// ⚠️ MEASURED, NOT WRITTEN DOWN: the bitmap is in the device's colour space, so the bytes
    /// a colour is drawn as differ from its sRGB value and from one machine to the next.
    private static let inkAsDrawn: [Int] = {
        let swatch = Swatch(frame: NSRect(x: 0, y: 0, width: 4, height: 4))
        swatch.color = NSColor(DistrictColors.resolve(.light).destructive)
        var pixel = [Int](repeating: 0, count: 4)
        drawing(of: swatch)?.getPixel(&pixel, atX: 2, y: 2)
        return pixel
    }()

    /// A glyph's core in `ink`.
    ///
    /// ⚠️ TIGHT ON PURPOSE: a destructive button's chip ink (#930A2D) on its pink tint blends
    /// into reds a looser match took for the line, and the line's own glyph cores are drawn
    /// within a few units of the ink on every drawing measured.
    private static func isInk(_ pixel: [Int], _ ink: [Int]) -> Bool {
        (0 ..< 3).allSatisfy { abs(pixel[$0] - ink[$0]) <= 12 }
    }

    /// `view` drawn into a bitmap at one pixel per point, as the harness draws its images.
    private static func drawing(of view: NSView) -> NSBitmapImageRep? {
        let bounds = view.bounds
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(bounds.width),
            pixelsHigh: Int(bounds.height),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }
        bitmap.size = bounds.size
        view.cacheDisplay(in: bounds, to: bitmap)
        return bitmap
    }
}

private final class Swatch: NSView {
    var color = NSColor.clear

    override func draw(_ dirtyRect: NSRect) {
        color.setFill()
        dirtyRect.fill()
    }
}
