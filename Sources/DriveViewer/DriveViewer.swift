import SwiftUI
import AVKit
import MapKit
import AppKit

@main
struct DriveViewerApp: App {
    var body: some Scene {
        WindowGroup { ContentView().frame(minWidth: 900, minHeight: 600) }
    }
}

@MainActor
final class Viewer: ObservableObject {
    @Published var recordings: [Recording] = []
    @Published var selected: Recording? { didSet { load() } }
    @Published var category = "すべて"
    @Published var filterDates = false
    @Published var searchFrom = Calendar.current.startOfDay(for: Date())
    @Published var searchThrough = Date()
    @Published var continuous = true
    @Published var folderName = "フォルダを選択してください"
    @Published var points: [GPSPoint] = []
    @Published var elapsed: Double = 0
    @Published var duration: Double = 0
    @Published var playing = false
    @Published var error: String?
    @Published var exportOpen = false
    @Published var exporting = false
    @Published var exportMessage: String?
    let front = AVPlayer()
    let rear = AVPlayer()
    private var observers: [Any] = []
    private var root: URL?
    private var endObserver: NSObjectProtocol?
    private var primary: AVPlayer { selected?.front != nil ? front : rear }

    init() {
        front.isMuted = false
        rear.isMuted = true
        for player in [front, rear] {
            observers.append(player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] _ in
                Task { @MainActor in self?.tick() }
            })
        }
    }
    func open() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "開く"
        panel.message = "ドライブレコーダーのルートフォルダを選択してください"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        root = url
        folderName = url.lastPathComponent
        selected = nil
        recordings = RecordingScanner.scan(url)
        if recordings.isEmpty { error = "対応する録画や写真が見つかりません。NORMAL、REAR などを含むルートフォルダを選んでください。" }
    }
    func load() {
        front.pause(); rear.pause()
        front.replaceCurrentItem(with: nil); rear.replaceCurrentItem(with: nil)
        points = []; elapsed = 0; duration = 0; playing = false
        if let endObserver { NotificationCenter.default.removeObserver(endObserver); self.endObserver = nil }
        guard let recording = selected else { return }
        if !recording.isPhoto {
            if let url = recording.front { front.replaceCurrentItem(with: AVPlayerItem(url: url)) }
            if let url = recording.rear { rear.replaceCurrentItem(with: AVPlayerItem(url: url)) }
        }
        if !recording.isPhoto, let item = primary.currentItem {
            endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.finished(item) }
            }
        }
        if let url = recording.nmea, let text = try? String(contentsOf: url, encoding: .utf8) { points = NMEAParser.parse(text) }
    }
    func finished(_ item: AVPlayerItem) {
        guard primary.currentItem === item, playing, let current = selected else { return }
        front.pause(); rear.pause(); playing = false
        if continuous, let next = RecordingSelection.next(after: current, in: recordings) {
            selected = next
            toggle()
        }
    }
    func toggle() {
        guard selected?.isPhoto == false else { return }
        if playing { front.pause(); rear.pause(); playing = false }
        else {
            if duration > 0 && elapsed >= duration - 0.1 { seek(0) }
            if selected?.front != nil { front.play() }
            if selected?.rear != nil { rear.play() }
            playing = true
        }
    }
    func seek(_ seconds: Double) {
        let time = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        front.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
        rear.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
        elapsed = seconds
    }
    func tick() {
        guard selected != nil else { return }
        let time = primary.currentTime().seconds
        if time.isFinite { elapsed = time }
        if let d = primary.currentItem?.duration.seconds, d.isFinite && d > 0 { duration = d }
        if let item = primary.currentItem, item.status == .failed {
            error = "映像を開けませんでした: \(item.error?.localizedDescription ?? "不明なエラー")"
            front.pause(); rear.pause(); playing = false
            primary.replaceCurrentItem(with: nil)
        }
        if playing, selected?.front != nil, selected?.rear != nil {
            let delta = rear.currentTime().seconds - front.currentTime().seconds
            if delta.isFinite && abs(delta) > 0.5 { rear.seek(to: front.currentTime(), toleranceBefore: .zero, toleranceAfter: .zero) }
        }
    }
    var currentPoint: GPSPoint? {
        guard let first = points.first else { return nil }
        let target = first.time.addingTimeInterval(elapsed)
        return points.last(where: { $0.time <= target }) ?? first
    }
}

struct ContentView: View {
    @StateObject private var viewer = Viewer()
    @State private var enlargedCamera: Camera?
    @State private var showSidebar = true
    @StateObject private var fullscreen = FullscreenPlayer()
    private let labels = ["NORMAL": "通常", "EVENT": "イベント", "MANUAL": "手動", "PARKING": "駐車", "PICTURE": "写真"]
    var body: some View {
        HSplitView {
            if showSidebar {
            VStack(alignment: .leading) {
                Button("フォルダを開く…") { viewer.open() }.keyboardShortcut("o")
                Text(viewer.folderName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Picker("種類", selection: $viewer.category) {
                    Text("すべて").tag("すべて")
                    ForEach(RecordingScanner.categories, id: \.self) { Text(labels[$0] ?? $0).tag($0) }
                }
                Toggle("日時で絞り込む", isOn: $viewer.filterDates)
                if viewer.filterDates {
                    DatePicker("開始", selection: $viewer.searchFrom, displayedComponents: [.date, .hourAndMinute])
                    DatePicker("終了", selection: $viewer.searchThrough, displayedComponents: [.date, .hourAndMinute])
                    if viewer.searchFrom > viewer.searchThrough { Text("終了日時は開始日時以降にしてください").font(.caption).foregroundStyle(.red) }
                }
                List(selection: $viewer.selected) {
                    ForEach(RecordingSelection.filtered(viewer.recordings, category: viewer.category, from: viewer.filterDates ? viewer.searchFrom : nil, through: viewer.filterDates ? (Calendar.current.dateInterval(of: .minute, for: viewer.searchThrough)?.end.addingTimeInterval(-0.001) ?? viewer.searchThrough) : nil)) { recording in
                        VStack(alignment: .leading) {
                            Text(recording.title)
                            Text("\(labels[recording.category] ?? recording.category)  \(recording.front == nil ? "" : "前 ")\(recording.rear == nil ? "" : "後 ")\(recording.nmea == nil ? "" : "GPS")")
                                .font(.caption).foregroundStyle(.secondary)
                        }.tag(recording)
                    }
                }
                HStack {
                    Text("\(viewer.recordings.count) 件").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("期間を書き出す…") { viewer.exportOpen = true }.disabled(viewer.recordings.isEmpty || viewer.exporting)
                }
            }.padding(10).frame(minWidth: 220, idealWidth: 260, maxWidth: 400)
            }
            Group {
            if let recording = viewer.selected {
                VStack(alignment: .leading, spacing: 10) {
                    Text(recording.title + "  " + (labels[recording.category] ?? recording.category)).font(.headline)
                    if enlargedCamera != nil {
                        Button("並べて表示") { enlargedCamera = nil }
                    }
                    HStack(alignment: .top, spacing: 10) {
                        if enlargedCamera == nil || enlargedCamera == .front {
                            camera("前方", direction: .front, url: recording.front, player: viewer.front, photo: recording.isPhoto)
                        }
                        if enlargedCamera == nil || enlargedCamera == .rear {
                            camera("後方", direction: .rear, url: recording.rear, player: viewer.rear, photo: recording.isPhoto)
                        }
                    }.frame(maxHeight: .infinity)
                    if !recording.isPhoto {
                        HStack {
                            Button(viewer.playing ? "一時停止" : "再生") { viewer.toggle() }.keyboardShortcut(.space, modifiers: [])
                            Text(clock(viewer.elapsed)).monospacedDigit()
                            Slider(value: Binding(get: { min(viewer.elapsed, max(viewer.duration, 0.01)) }, set: { viewer.seek($0) }), in: 0...max(viewer.duration, 0.01))
                            Text(clock(viewer.duration)).monospacedDigit()
                            Toggle("次を再生", isOn: $viewer.continuous).help("同じ種類の次の録画を再生します。時間が空いていても移動します。")
                        }
                    }
                    if !viewer.points.isEmpty {
                        HStack(alignment: .top) {
                            RouteMap(points: viewer.points, current: viewer.currentPoint).frame(height: 180)
                            VStack(alignment: .leading, spacing: 8) {
                                Text("GPS").font(.headline)
                                if let p = viewer.currentPoint {
                                    Text(String(format: "%.5f, %.5f", p.latitude, p.longitude)).textSelection(.enabled)
                                    if let speed = p.speed { Text(String(format: "%.1f km/h", speed)) }
                                    Text(p.time.formatted(date: .abbreviated, time: .standard)).font(.caption)
                                }
                                Text("位置は GPS 記録の先頭を映像の先頭に合わせた目安です。" ).font(.caption).foregroundStyle(.secondary)
                            }.frame(width: 210, alignment: .leading)
                        }
                    } else if !recording.isPhoto { Text("GPS 記録なし").foregroundStyle(.secondary) }
                }.padding()
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "video.bubble.left").font(.system(size: 44)).foregroundStyle(.secondary)
                    Text("ドライブレコーダーの記録を開く").font(.title2)
                    Text("フォルダを選び、左の一覧から映像や写真を選択してください。") .foregroundStyle(.secondary)
                    Button("フォルダを開く…") { viewer.open() }
                }
            }
            }.frame(minWidth: 600, maxWidth: .infinity, maxHeight: .infinity)
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button { showSidebar.toggle() } label: { Image(systemName: "sidebar.left") }
                    .help(showSidebar ? "サイドバーを隠す" : "サイドバーを表示")
            }
        }
        .sheet(isPresented: $viewer.exportOpen) { ExportView(viewer: viewer) }
        .alert("お知らせ", isPresented: Binding(get: { viewer.exportMessage != nil }, set: { if !$0 { viewer.exportMessage = nil } })) { Button("OK") { viewer.exportMessage = nil } } message: { Text(viewer.exportMessage ?? "") }
        .alert("エラー", isPresented: Binding(get: { viewer.error != nil }, set: { if !$0 { viewer.error = nil } })) { Button("OK") { viewer.error = nil } } message: { Text(viewer.error ?? "") }
    }
    @ViewBuilder func camera(_ label: String, direction: Camera, url: URL?, player: AVPlayer, photo: Bool) -> some View {
        VStack(alignment: .leading) {
            HStack {
                Text(label).font(.subheadline.bold())
                Spacer()
                if url != nil && !photo {
                    Button("\(label)を全画面表示") { fullscreen.show(player: player, title: label) }
                }
            }
            if let url {
                if photo, let image = NSImage(contentsOf: url) {
                    Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity)
                        .overlay {
                            Button { enlargedCamera = enlargedCamera == direction ? nil : direction } label: { Color.clear.contentShape(Rectangle()) }
                                .buttonStyle(.plain)
                                .accessibilityLabel(enlargedCamera == direction ? "\(label)を元に戻す" : "\(label)を拡大")
                        }
                }
                else if !photo {
                    PlayerView(player: player).frame(maxWidth: .infinity, maxHeight: .infinity)
                        .overlay {
                            Button { enlargedCamera = enlargedCamera == direction ? nil : direction } label: { Color.clear.contentShape(Rectangle()) }
                                .buttonStyle(.plain)
                                .accessibilityLabel(enlargedCamera == direction ? "\(label)を元に戻す" : "\(label)を拡大")
                                .help(enlargedCamera == direction ? "クリックして並べて表示" : "クリックして拡大")
                        }
                }
                else { Text("画像を開けません").frame(maxWidth: .infinity, maxHeight: .infinity) }
            } else { Text("記録なし").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.black.opacity(0.05))
    }
    func clock(_ value: Double) -> String { let s = value.isFinite ? max(0, Int(value)) : 0; return String(format: "%02d:%02d", s / 60, s % 60) }
}

struct ExportView: View {
    @ObservedObject var viewer: Viewer
    @Environment(\.dismiss) private var dismiss
    @State private var category: String
    @State private var camera: Camera = .front
    @State private var exportError: String?
    @State private var from: Date
    @State private var to: Date
    init(viewer: Viewer) {
        self.viewer = viewer
        let selected = viewer.selected
        let date = selected?.date ?? viewer.recordings.compactMap(\.date).max() ?? Date()
        let start = Calendar.current.dateInterval(of: .minute, for: date)?.start ?? date
        _category = State(initialValue: selected.flatMap { $0.isPhoto ? nil : $0.category } ?? "NORMAL")
        _from = State(initialValue: start)
        _to = State(initialValue: start.addingTimeInterval(120))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("期間を書き出す").font(.title2.bold())
            Picker("録画の種類", selection: $category) {
                Text("通常").tag("NORMAL"); Text("イベント").tag("EVENT"); Text("手動").tag("MANUAL"); Text("駐車").tag("PARKING")
            }
            Picker("カメラ", selection: $camera) { ForEach(Camera.allCases) { Text($0.rawValue).tag($0) } }
            DatePicker("開始", selection: $from, displayedComponents: [.date, .hourAndMinute])
            DatePicker("終了", selection: $to, displayedComponents: [.date, .hourAndMinute])
            Text("指定期間に重なる映像を時系列に連結します。録画のない時間は省き、重複部分は繰り返しません。前方と後方は別々に書き出します。日時は Mac の時間帯で解釈します。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if viewer.exporting { ProgressView("書き出し中…").controlSize(.small) }
            HStack {
                Spacer()
                Button("キャンセル") { dismiss() }.disabled(viewer.exporting)
                Button("保存先を選ぶ…") { startExport() }.disabled(viewer.exporting || from >= to)
            }
        }.padding(24).frame(width: 490)
        .alert("書き出しエラー", isPresented: Binding(get: { exportError != nil }, set: { if !$0 { exportError = nil } })) { Button("OK") { exportError = nil } } message: { Text(exportError ?? "") }
    }
    func startExport() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "DriveViewer-export.mp4"
        panel.allowedContentTypes = [.mpeg4Movie]
        guard panel.runModal() == .OK, let output = panel.url else { return }
        guard !FileManager.default.fileExists(atPath: output.path) else {
            exportError = VideoExport.Failure.alreadyExists.localizedDescription
            return
        }
        viewer.exporting = true
        let records = viewer.recordings, selectedCategory = category, selectedCamera = camera, start = from, end = to
        Task {
            do {
                let result = try await VideoExport.export(recordings: records, category: selectedCategory, camera: selectedCamera, from: start, to: end, output: output)
                viewer.exporting = false
                dismiss()
                viewer.exportMessage = "\(result.parts) 件の映像を連結しました（約 \(Int(result.duration)) 秒）。\n\(output.path)"
            } catch {
                viewer.exporting = false
                exportError = error.localizedDescription
            }
        }
    }
}

@MainActor
final class FullscreenPlayer: NSObject, ObservableObject, NSWindowDelegate {
    private var window: NSWindow?
    func show(player: AVPlayer, title: String) {
        guard window == nil else { return }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 540), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = title
        window.isReleasedWhenClosed = false
        window.collectionBehavior = .fullScreenPrimary
        window.delegate = self
        window.contentView = NSHostingView(rootView: FullscreenVideo(player: player) { [weak window] in
            window?.toggleFullScreen(nil)
        })
        self.window = window
        window.center()
        window.makeKeyAndOrderFront(nil)
        window.toggleFullScreen(nil)
    }
    func windowDidExitFullScreen(_ notification: Notification) {
        window?.close()
        window = nil
    }
    func windowWillClose(_ notification: Notification) { window = nil }
}

struct FullscreenVideo: View {
    let player: AVPlayer
    let close: () -> Void
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            PlayerView(player: player).frame(maxWidth: .infinity, maxHeight: .infinity)
            Button("全画面を終了", action: close)
                .keyboardShortcut(.escape, modifiers: [])
                .padding(18)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct PlayerView: NSViewRepresentable {
    let player: AVPlayer
    func makeNSView(context: Context) -> AVPlayerView { let view = AVPlayerView(); view.controlsStyle = .none; view.player = player; return view }
    func updateNSView(_ view: AVPlayerView, context: Context) { view.player = player }
}

struct RouteMap: NSViewRepresentable {
    let points: [GPSPoint]
    let current: GPSPoint?
    final class Coordinator: NSObject, MKMapViewDelegate {
        var signature = ""
        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            let r = MKPolylineRenderer(overlay: overlay); r.strokeColor = .systemBlue; r.lineWidth = 4; return r
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> MKMapView { let map = MKMapView(); map.delegate = context.coordinator; return map }
    func updateNSView(_ map: MKMapView, context: Context) {
        let signature = "\(points.first?.time.timeIntervalSince1970 ?? 0)-\(points.count)"
        if signature != context.coordinator.signature {
            context.coordinator.signature = signature
            map.removeOverlays(map.overlays)
            let coordinates = points.map(\.coordinate)
            let line = MKPolyline(coordinates: coordinates, count: coordinates.count)
            map.addOverlay(line)
            if coordinates.count > 1 { map.setVisibleMapRect(line.boundingMapRect, edgePadding: NSEdgeInsets(top: 25, left: 25, bottom: 25, right: 25), animated: false) }
            else if let p = points.first { map.setRegion(MKCoordinateRegion(center: p.coordinate, latitudinalMeters: 500, longitudinalMeters: 500), animated: false) }
        }
        map.removeAnnotations(map.annotations)
        if let current { let pin = MKPointAnnotation(); pin.coordinate = current.coordinate; pin.title = "現在位置"; map.addAnnotation(pin) }
    }
}
