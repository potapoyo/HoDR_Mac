import XCTest
@testable import DriveViewer

final class RecordingTests: XCTestCase {
    func testRMCParsingAndDuplicates() {
        let line = "$GPRMC,042809.971,A,3547.8755,N,13948.1124,E,11.98,220.58,301126,,,A,V*2C"
        let points = NMEAParser.parse(line + "\n" + line + "\n$GPRMC,042810,V,,,,,,,301126")
        XCTAssertEqual(points.count, 1)
        XCTAssertEqual(points[0].latitude, 35.797925, accuracy: 0.000001)
        XCTAssertEqual(points[0].longitude, 139.8018733, accuracy: 0.000001)
        XCTAssertEqual(points[0].speed!, 22.18696, accuracy: 0.00001)
        XCTAssertEqual(points[0].time.timeIntervalSince1970, 1796012889, accuracy: 1)
    }
    func testScannerPairsAndIncludesRearOnly() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        for directory in ["NORMAL", "REAR/NORMAL", "System/NMEA/NORMAL"] { try FileManager.default.createDirectory(at: root.appendingPathComponent(directory), withIntermediateDirectories: true) }
        for path in ["NORMAL/261130132809.MP4", "REAR/NORMAL/261130132809.MP4", "REAR/NORMAL/261130132810.MP4", "System/NMEA/NORMAL/261130132809.NMEA"] { FileManager.default.createFile(atPath: root.appendingPathComponent(path).path, contents: Data()) }
        let list = RecordingScanner.scan(root)
        XCTAssertEqual(list.count, 2)
        let pair = try XCTUnwrap(list.first { $0.name == "261130132809" })
        XCTAssertNotNil(pair.front); XCTAssertNotNil(pair.rear); XCTAssertNotNil(pair.nmea)
        XCTAssertEqual(pair.title, "2026/11/30 13:28:09")
        XCTAssertNil(list.first?.front)
    }
}

extension RecordingTests {
    func testDateFilteringAndNextInSameCategory() throws {
        func record(_ name: String, _ category: String = "NORMAL") -> Recording {
            Recording(category: category, name: name, front: URL(fileURLWithPath: "/tmp/\(name).mp4"), rear: nil, nmea: nil)
        }
        let first = record("261130132809"), second = record("261130133009")
        let other = record("261130132900", "EVENT"), invalid = record("invalid")
        let all = [second, other, first, invalid]
        XCTAssertEqual(RecordingSelection.next(after: first, in: all), second)
        XCTAssertEqual(RecordingSelection.filtered(all, category: "すべて", from: first.date, through: first.date), [first])
        XCTAssertNil(invalid.date)
        XCTAssertNil(record("261332250000").date)
    }
}
