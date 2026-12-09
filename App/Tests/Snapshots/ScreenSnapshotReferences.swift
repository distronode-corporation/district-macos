import AppKit
import SnapshotTesting
import XCTest

/// Comparing a drawing with its committed reference, as SnapshotTesting names and finds it.
extension ScreenSnapshotCase {
    func compare(_ image: NSImage, named name: String, file: StaticString, testName: String, line: UInt) {
        let suite = Self.suite(self)
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DistrictSnapshots", isDirectory: true)
            .appendingPathComponent(suite, isDirectory: true)
        Self.stageReference(of: suite, file: "\(Self.sanitized(testName)).\(Self.sanitized(name)).png", in: directory)
        // ⚠️ 98% PERCEPTUAL: a pixel counts as the same when a person could not tell the
        // difference (anti-aliasing that moves by a fraction). ⚠️ AND 99.98% OF PIXELS MUST PASS:
        // at most 1 in 5,000 may differ (192 in the regular window), far fewer than any changed
        // word draws. The Account screen's last pixel row, where a scrolled form is cut off,
        // differed in 52 pixels between two runs of the same commit (run 45850364894).
        let failure = verifySnapshot(
            of: image,
            as: .image(precision: 0.9998, perceptualPrecision: 0.98),
            named: name,
            snapshotDirectory: directory.path,
            file: file,
            testName: testName,
            line: line
        )
        if let failure {
            XCTFail("\(failure)\nSNAPSHOT-DIR \(directory.path)", file: file, line: line)
        }
    }

    static func suite(_ test: XCTestCase) -> String {
        String(describing: type(of: test))
    }

    /// SnapshotTesting's file-name rule: every run of non-word characters becomes one `-`, and
    /// none is left at either end.
    static func sanitized(_ component: String) -> String {
        component
            .replacingOccurrences(of: "\\W+", with: "-", options: .regularExpression)
            .replacingOccurrences(of: "^-|-$", with: "", options: .regularExpression)
    }

    /// Put this one image's committed reference where SnapshotTesting looks for it, or nothing.
    ///
    /// ⛔ THE FILE IS DELETED FIRST, so an image an earlier run RECORDED there (a missing
    /// reference) can never pass as a reference on a retry. Only this image's file is touched:
    /// the images other tests in the suite recorded in this run stay for the `app` job to collect.
    static func stageReference(of suite: String, file: String, in directory: URL) {
        let manager = FileManager.default
        try? manager.createDirectory(at: directory, withIntermediateDirectories: true)
        let target = directory.appendingPathComponent(file)
        try? manager.removeItem(at: target)
        guard let source = Bundle(for: ScreenSnapshotCase.self).resourceURL?
            .appendingPathComponent("__Snapshots__", isDirectory: true)
            .appendingPathComponent(suite, isDirectory: true)
            .appendingPathComponent(file),
            manager.fileExists(atPath: source.path)
        else { return }
        try? manager.copyItem(at: source, to: target)
    }
}
