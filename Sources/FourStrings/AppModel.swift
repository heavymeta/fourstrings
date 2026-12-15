import AVFoundation
import Combine
import Foundation
import FourStringsCore

struct DeviceChoice: Identifiable, Hashable {
    let id: String
    let name: String
}

final class AppModel: ObservableObject {
    let cameraA = CameraStream(label: "front")
    let cameraB = CameraStream(label: "bowside")
    let micA = AudioStream(label: "micA")
    let micB = AudioStream(label: "micB")

    @Published var videoChoices: [DeviceChoice] = []
    @Published var audioChoices: [DeviceChoice] = []
    @Published var cameraAID: String = ""
    @Published var cameraBID: String = ""
    @Published var micAID: String = ""
    @Published var micBID: String = ""
    @Published var cameraOffsetMS: Double = 0
    @Published var permission = "Asking for camera and microphone access..."
    @Published var score: Score?
    @Published var scoreMessage = ""
    @Published var recordingMessage = ""

    private var videoDevices: [AVCaptureDevice] = []
    private var audioDevices: [AVCaptureDevice] = []
    private var timer: Timer?
    private var started = false
    private var offsetSamples: [Double] = []
    let logDirectory: URL?

    init() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--log-dir"), i + 1 < args.count {
            logDirectory = URL(fileURLWithPath: args[i + 1], isDirectory: true)
        } else {
            logDirectory = nil
        }
    }

    func start() {
        guard !started else { return }
        started = true
        loadScore()
        AVCaptureDevice.requestAccess(for: .video) { video in
            AVCaptureDevice.requestAccess(for: .audio) { audio in
                DispatchQueue.main.async {
                    self.permission = "Camera: \(video ? "allowed" : "denied"). Microphone: \(audio ? "allowed" : "denied")."
                    self.refreshDevices(selectDefaults: true)
                    self.timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in self.tick() }
                }
            }
        }
    }

    func refreshDevices(selectDefaults: Bool = false) {
        videoDevices = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
            mediaType: .video, position: .unspecified).devices
        audioDevices = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external],
            mediaType: .audio, position: .unspecified).devices
        videoChoices = videoDevices.map { DeviceChoice(id: $0.uniqueID, name: $0.localizedName) }
        audioChoices = audioDevices.map { DeviceChoice(id: $0.uniqueID, name: $0.localizedName) }
        if selectDefaults {
            cameraAID = videoDevices.first?.uniqueID ?? ""
            cameraBID = videoDevices.count > 1 ? videoDevices[1].uniqueID : ""
            micAID = audioDevices.first?.uniqueID ?? ""
            micBID = audioDevices.count > 1 ? audioDevices[1].uniqueID : ""
            applySelection()
        }
    }

    func applySelection() {
        func video(_ id: String) -> AVCaptureDevice? { videoDevices.first { $0.uniqueID == id } }
        func audio(_ id: String) -> AVCaptureDevice? { audioDevices.first { $0.uniqueID == id } }
        if cameraBID == cameraAID { cameraBID = "" }
        if micBID == micAID { micBID = "" }
        cameraA.use(device: video(cameraAID))
        cameraB.use(device: video(cameraBID))
        micA.use(device: audio(micAID))
        micB.use(device: audio(micBID))
        offsetSamples.removeAll()
    }

    func toggleRecording() {
        if cameraA.isRecording || cameraB.isRecording {
            cameraA.stopRecording()
            cameraB.stopRecording()
            recordingMessage = "Saved to the logs folder."
            return
        }
        guard let dir = logDirectory else {
            recordingMessage = "No log folder: launch through build.command to record."
            return
        }
        let stamp = Int(Date().timeIntervalSince1970)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        cameraA.startRecording(to: dir.appendingPathComponent("clip-\(stamp)-front.mov"))
        cameraB.startRecording(to: dir.appendingPathComponent("clip-\(stamp)-bowside.mov"))
        recordingMessage = "Recording both cameras..."
    }

    private func loadScore() {
        let name = "BWV 1007 Prelude - Becker fingering.musicxml"
        var candidates: [URL] = []
        if let resources = Bundle.main.resourceURL {
            candidates.append(resources.appendingPathComponent("Scores").appendingPathComponent(name))
        }
        candidates.append(URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Scores").appendingPathComponent(name))
        for url in candidates where FileManager.default.fileExists(atPath: url.path) {
            do {
                score = try MusicXMLParser.parse(url: url)
                scoreMessage = "Loaded \(url.lastPathComponent)"
                return
            } catch {
                scoreMessage = "Could not read the score: \(error)"
                return
            }
        }
        scoreMessage = "Score file not found."
    }

    private func tick() {
        let a = cameraA.latestHostTime
        let b = cameraB.latestHostTime
        if a > 0 && b > 0 {
            // With both cameras near 30 fps, frame times on one clock should differ by under one frame.
            offsetSamples.append((a - b) * 1000)
            if offsetSamples.count > 20 { offsetSamples.removeFirst() }
            cameraOffsetMS = offsetSamples.reduce(0, +) / Double(offsetSamples.count)
        }
        writeStatus()
    }

    private func writeStatus() {
        guard let dir = logDirectory else { return }
        func camera(_ c: CameraStream) -> [String: Any] {
            ["device": c.deviceName, "fps": (c.fps * 10).rounded() / 10, "width": c.width, "height": c.height,
             "frames": c.frameCount, "joints": c.jointCount, "pose": c.poseNote, "hostTime": c.latestHostTime,
             "recording": c.isRecording, "lastRecording": c.lastRecording]
        }
        func mic(_ m: AudioStream) -> [String: Any] {
            ["device": m.deviceName, "sampleRate": m.sampleRate, "levelDB": (m.levelDB * 10).rounded() / 10,
             "note": m.noteName, "frequency": (m.frequency * 100).rounded() / 100,
             "cents": (m.cents * 10).rounded() / 10, "clarity": (m.clarity * 100).rounded() / 100,
             "pitchedFrames": m.pitchedFrames, "totalFrames": m.totalFrames, "hostTime": m.latestHostTime]
        }
        let status: [String: Any] = [
            "written": ISO8601DateFormatter().string(from: Date()),
            "permission": permission,
            "videoDevices": videoChoices.map { $0.name },
            "audioDevices": audioChoices.map { $0.name },
            "cameraA": camera(cameraA), "cameraB": camera(cameraB),
            "cameraOffsetMS": (cameraOffsetMS * 10).rounded() / 10,
            "micA": mic(micA), "micB": mic(micB),
            "score": ["message": scoreMessage, "bars": score?.bars.count ?? 0, "notes": score?.notes.count ?? 0],
        ]
        if let data = try? JSONSerialization.data(withJSONObject: status, options: [.prettyPrinted, .sortedKeys]) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? data.write(to: dir.appendingPathComponent("spike-status.json"), options: .atomic)
        }
    }
}
