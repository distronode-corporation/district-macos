import AppKit
@testable import DistrictMac
import SwiftUI
import Testing

/// A field held to its lines (``View/districtFieldLines(_:)``, #149, #193) is the same height
/// whichever of its two line heights macOS gave it, and still grows past its floor.
///
/// ⚠️ A STAND-IN OF A FIXED HEIGHT, NOT A `TextField`: which line height a real field gets is
/// what changes from drawing to drawing, so a real one would pass or fail by chance. The stand-in
/// is each measured height (17 and 20 points a line), and the floor must hide the difference.
@MainActor
struct DistrictFieldLinesTests {
    @Test func `a field of either line height is drawn at its floor`() {
        for lines in [1, 2] {
            let floor = CGFloat(lines) * DistrictFieldLine.height
            for line in [17.0, 20.0] {
                #expect(height(of: CGFloat(lines) * line, heldTo: lines) == floor)
            }
        }
    }

    /// The note box's `lineLimit` lets it grow to five lines; the floor must not cap it.
    @Test func `a field taller than its floor keeps its own height`() {
        #expect(height(of: 100, heldTo: 2) == 100)
    }

    private func height(of natural: CGFloat, heldTo lines: Int) -> CGFloat {
        NSHostingView(rootView: Color.clear.frame(width: 100, height: natural).districtFieldLines(lines))
            .fittingSize.height
    }
}
