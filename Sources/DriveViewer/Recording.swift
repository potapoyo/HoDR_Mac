import Foundation
import CoreLocation

struct Recording: Identifiable, Hashable {
    let category: String
    let name: String
    let front: URL?
    let rear: URL?
    let nmea: URL?
    var id: String { "\(category)/\(name)" }
    var isPhoto: Bool { category == "PICTURE" }
    var date: Date? {
        guard name.count == 12, name.allSatisfy(\.isNumber) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .current
        formatter.dateFormat = "yyMMddHHmmss"
        formatter.isLenient = false
        guard let date = formatter.date(from: name), formatter.string(from: date) == name else { return nil }
        return date
    }
    var title: String {
        guard name.count == 12, name.allSatisfy(\.isNumber) else { return name }
        let s = Array(name)
        return "20\(String(s[0...1]))/\(String(s[2...3]))/\(String(s[4...5])) \(String(s[6...7])):\(String(s[8...9])):\(String(s[10...11]))"
    }
}

enum RecordingScanner {
    static let categories = ["NORMAL", "EVENT", "MANUAL", "PARKING", "PICTURE"]
    static func scan(_ root: URL) -> [Recording] {
        let fm = FileManager.default
        return categories.flatMap { category -> [Recording] in
            func files(_ path: [String]) -> [URL] {
                let dir = path.reduce(root) { $0.appendingPathComponent($1, isDirectory: true) }
                return (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
            }
            let extensions = category == "PICTURE" ? ["jpg", "jpeg"] : ["mp4"]
            func index(_ urls: [URL]) -> [String: URL] {
                Dictionary(urls.filter { extensions.contains($0.pathExtension.lowercased()) }.map { ($0.deletingPathExtension().lastPathComponent, $0) }, uniquingKeysWith: { a, _ in a })
            }
            let front = index(files([category]))
            let rear = index(files(["REAR", category]))
            let gps = Dictionary(files(["System", "NMEA", category]).filter { $0.pathExtension.lowercased() == "nmea" }.map { ($0.deletingPathExtension().lastPathComponent, $0) }, uniquingKeysWith: { a, _ in a })
            return Set(front.keys).union(rear.keys).map { Recording(category: category, name: $0, front: front[$0], rear: rear[$0], nmea: gps[$0]) }
        }.sorted { $0.name > $1.name }
    }
}

struct GPSPoint {
    let time: Date
    let latitude: Double
    let longitude: Double
    let speed: Double?
    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
}

enum NMEAParser {
    static func parse(_ text: String) -> [GPSPoint] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "ddMMyyHHmmss"
        var result: [GPSPoint] = []
        for line in text.components(separatedBy: .newlines) {
            let f = line.components(separatedBy: ",")
            guard f.count > 9, ["$GPRMC", "$GNRMC"].contains(f[0]), f[2] == "A", f[1].count >= 6, f[9].count == 6,
                  let date = formatter.date(from: f[9] + f[1].prefix(6)),
                  let lat = coordinate(f[3], hemisphere: f[4], latitude: true),
                  let lon = coordinate(f[5], hemisphere: f[6], latitude: false) else { continue }
            if result.last?.time == date { continue }
            result.append(GPSPoint(time: date, latitude: lat, longitude: lon, speed: Double(f[7]).map { $0 * 1.852 }))
        }
        return result.sorted { $0.time < $1.time }
    }
    private static func coordinate(_ value: String, hemisphere: String, latitude: Bool) -> Double? {
        guard let raw = Double(value), raw >= 0, (latitude ? ["N", "S"] : ["E", "W"]).contains(hemisphere) else { return nil }
        let degrees = floor(raw / 100), minutes = raw - degrees * 100
        guard minutes < 60, degrees <= (latitude ? 90 : 180), !(degrees == (latitude ? 90 : 180) && minutes > 0) else { return nil }
        return (degrees + minutes / 60) * (["S", "W"].contains(hemisphere) ? -1 : 1)
    }
}


enum RecordingSelection {
    static func filtered(_ recordings: [Recording], category: String, from: Date?, through: Date?) -> [Recording] {
        recordings.filter { r in
            guard category == "すべて" || r.category == category else { return false }
            guard from != nil || through != nil else { return true }
            guard let date = r.date else { return false }
            return (from == nil || date >= from!) && (through == nil || date <= through!)
        }
    }
    static func next(after current: Recording, in recordings: [Recording]) -> Recording? {
        guard let date = current.date else { return nil }
        return recordings.filter { !$0.isPhoto && $0.category == current.category && ($0.date.map { $0 > date } ?? false) }
            .min { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
    }
}
