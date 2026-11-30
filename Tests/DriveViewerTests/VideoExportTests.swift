import XCTest
import AVFoundation
@testable import DriveViewer

final class VideoExportTests: XCTestCase {
    func testPlanTrimsAndRemovesGapsAndOverlaps() {
        let start = Date(timeIntervalSince1970: 1000)
        let urls = ["a", "b", "c"].map { URL(fileURLWithPath: "/tmp/\($0)") }
        let parts = VideoExport.plan([(urls[1], start.addingTimeInterval(8), 10), (urls[0], start, 10), (urls[2], start.addingTimeInterval(25), 10)], from: start.addingTimeInterval(3), to: start.addingTimeInterval(30))
        XCTAssertEqual(parts.map(\.sourceStart), [3, 2, 0])
        XCTAssertEqual(parts.map(\.duration), [7, 8, 5])
        XCTAssertEqual(parts.map(\.url), urls)
    }
    func testActualRecordingExportWhenProvided() async throws {
        guard let path = ProcessInfo.processInfo.environment["DRIVEVIEWER_TEST_RECORDINGS"] else { throw XCTSkip("Set DRIVEVIEWER_TEST_RECORDINGS to a local recorder root") }
        let records = RecordingScanner.scan(URL(fileURLWithPath: path))
        let first = try XCTUnwrap(records.first { $0.category == "NORMAL" && $0.name == "261130132809" })
        let start = try XCTUnwrap(first.date).addingTimeInterval(118)
        for camera in Camera.allCases {
            let output = FileManager.default.temporaryDirectory.appendingPathComponent("test-\(UUID()).mp4")
            defer { try? FileManager.default.removeItem(at: output) }
            let result = try await VideoExport.export(recordings: records, category: "NORMAL", camera: camera, from: start, to: start.addingTimeInterval(5), output: output)
            XCTAssertEqual(result.parts, 2)
            XCTAssertEqual(result.duration, 5, accuracy: 0.1)
            let asset = AVURLAsset(url: output)
            let duration = try await asset.load(.duration).seconds
            let tracks = try await asset.loadTracks(withMediaType: .video)
            XCTAssertEqual(duration, 5, accuracy: 0.2)
            XCTAssertFalse(tracks.isEmpty)
        }
    }
}
