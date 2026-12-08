import Foundation

/// The requests no rule answered, written where the `app` job can read them (#132).
extension ScreenSnapshotCase {
    /// The file every `SNAPSHOT-UNANSWERED` line of the run is appended to, beside the images
    /// in `DistrictSnapshots`.
    static var unansweredLog: URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("DistrictSnapshots", isDirectory: true)
            .appendingPathComponent("unanswered.log")
    }

    /// Say which requests no rule answered for the state `state` (`<suite>.<name>`).
    ///
    /// ⛔ TO A FILE, NOT ONLY STANDARD OUTPUT. The tests run inside the hosted app, whose
    /// standard output `xcodebuild` does not capture, so a printed line never reached the CI log
    /// or `xcodebuild-test.log` (#132). The `app` job finds `DistrictSnapshots` as it does for
    /// the images, prints this file into its log and keeps it in the `snapshots` artifact.
    static func reportUnanswered(_ routes: [String], in state: String) {
        let line = "SNAPSHOT-UNANSWERED \(state): \(routes.joined(separator: ", "))\n"
        print(line, terminator: "")
        let log = unansweredLog
        try? FileManager.default.createDirectory(
            at: log.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if let handle = try? FileHandle(forWritingTo: log) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(line.utf8))
        } else {
            try? Data(line.utf8).write(to: log)
        }
    }
}
