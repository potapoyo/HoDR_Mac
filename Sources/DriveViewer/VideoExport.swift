import Foundation
import AVFoundation

enum Camera: String, CaseIterable, Identifiable {
    case front = "前方", rear = "後方"
    var id: String { rawValue }
    func url(_ recording: Recording) -> URL? { self == .front ? recording.front : recording.rear }
}

struct ExportPart {
    let url: URL
    let sourceStart: Double
    let duration: Double
    let timelineStart: Date
}

enum VideoExport {
    enum Failure: LocalizedError {
        case invalidRange, noVideos, noVideoTrack, alreadyExists, cannotExport, exportFailed(String)
        var errorDescription: String? {
            switch self {
            case .invalidRange: return "終了日時は開始日時より後にしてください。"
            case .noVideos: return "指定期間に書き出せる映像がありません。"
            case .noVideoTrack: return "映像トラックを読み込めないファイルがあります。"
            case .alreadyExists: return "同じ名前のファイルが既にあります。別の名前を指定してください。"
            case .cannotExport: return "この映像を書き出せません。"
            case .exportFailed(let message): return "書き出しに失敗しました: \(message)"
            }
        }
    }
    // Only the portion intersecting the requested interval is included. Later overlaps
    // are trimmed so that the same time is not repeated; gaps are omitted.
    static func plan(_ candidates: [(URL, Date, Double)], from: Date, to: Date) -> [ExportPart] {
        var cursor = from
        var result: [ExportPart] = []
        for (url, start, length) in candidates.sorted(by: { $0.1 < $1.1 }) {
            guard length.isFinite, length > 0 else { continue }
            let end = start.addingTimeInterval(length)
            let lower = max(start, from, cursor)
            let upper = min(end, to)
            guard upper > lower else { continue }
            result.append(ExportPart(url: url, sourceStart: lower.timeIntervalSince(start), duration: upper.timeIntervalSince(lower), timelineStart: lower))
            cursor = upper
        }
        return result
    }
    static func export(recordings: [Recording], category: String, camera: Camera, from: Date, to: Date, output: URL) async throws -> (parts: Int, duration: Double) {
        guard from < to else { throw Failure.invalidRange }
        guard !FileManager.default.fileExists(atPath: output.path) else { throw Failure.alreadyExists }
        var candidates: [(URL, Date, Double)] = []
        for recording in recordings where recording.category == category && !recording.isPhoto {
            guard let date = recording.date, date < to, let url = camera.url(recording) else { continue }
            let duration = try await AVURLAsset(url: url).load(.duration).seconds
            candidates.append((url, date, duration))
        }
        let parts = plan(candidates, from: from, to: to)
        guard !parts.isEmpty else { throw Failure.noVideos }
        let composition = AVMutableComposition()
        guard let video = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let audio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw Failure.cannotExport }
        var position = CMTime.zero
        for (index, part) in parts.enumerated() {
            let asset = AVURLAsset(url: part.url)
            guard let videoSource = try await asset.loadTracks(withMediaType: .video).first else { throw Failure.noVideoTrack }
            let range = CMTimeRange(start: CMTime(seconds: part.sourceStart, preferredTimescale: 600), duration: CMTime(seconds: part.duration, preferredTimescale: 600))
            try video.insertTimeRange(range, of: videoSource, at: position)
            if index == 0 { video.preferredTransform = try await videoSource.load(.preferredTransform) }
            if let audioSource = try await asset.loadTracks(withMediaType: .audio).first {
                let audioRange = try await audioSource.load(.timeRange)
                let intersection = range.intersection(audioRange)
                if intersection.isValid && !intersection.isEmpty {
                    try audio.insertTimeRange(intersection, of: audioSource, at: position + (intersection.start - range.start))
                }
            }
            position = position + range.duration
        }
        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else { throw Failure.cannotExport }
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("driveviewer-\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: temp) }
        session.outputURL = temp
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true
        await withCheckedContinuation { continuation in session.exportAsynchronously { continuation.resume() } }
        guard session.status == .completed else { throw Failure.exportFailed(session.error?.localizedDescription ?? "不明なエラー") }
        // Moving only after completion prevents an incomplete output from being mistaken for a result.
        try FileManager.default.moveItem(at: temp, to: output)
        return (parts.count, parts.reduce(0) { $0 + $1.duration })
    }
}
