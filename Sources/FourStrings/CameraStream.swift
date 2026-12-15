import AVFoundation
import Vision
import Combine
import CoreMedia

struct Bone: Identifiable {
    let id: Int
    let a: CGPoint
    let b: CGPoint
}

/// One camera: capture session, body-pose detection, frame timing on the host clock, optional recording.
final class CameraStream: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate,
                          AVCaptureFileOutputRecordingDelegate {
    let session = AVCaptureSession()
    let label: String

    @Published var deviceName = "None"
    @Published var fps: Double = 0
    @Published var width: Int = 0
    @Published var height: Int = 0
    @Published var joints: [CGPoint] = []     // normalized, origin top-left
    @Published var bones: [Bone] = []
    @Published var isRecording = false
    @Published var lastRecording: String = ""

    /// Host-clock time in seconds of the most recent frame. Read from any thread.
    private(set) var latestHostTime: Double = 0
    private(set) var frameCount: Int = 0
    private(set) var jointCount: Int = 0
    private(set) var poseNote: String = ""

    private let queue: DispatchQueue
    private let videoOutput = AVCaptureVideoDataOutput()
    private let movieOutput = AVCaptureMovieFileOutput()
    private let poseRequest = VNDetectHumanBodyPoseRequest()
    private var outputsAdded = false
    private var windowStart: Double = 0
    private var windowFrames = 0

    private static let skeleton: [(VNHumanBodyPoseObservation.JointName, VNHumanBodyPoseObservation.JointName)] = [
        (.nose, .neck), (.neck, .leftShoulder), (.neck, .rightShoulder),
        (.leftShoulder, .leftElbow), (.leftElbow, .leftWrist),
        (.rightShoulder, .rightElbow), (.rightElbow, .rightWrist),
        (.neck, .root), (.root, .leftHip), (.root, .rightHip),
        (.leftHip, .leftKnee), (.leftKnee, .leftAnkle),
        (.rightHip, .rightKnee), (.rightKnee, .rightAnkle),
    ]

    init(label: String) {
        self.label = label
        self.queue = DispatchQueue(label: "fourstrings.camera.\(label)")
        super.init()
    }

    func use(device: AVCaptureDevice?) {
        queue.async {
            self.session.beginConfiguration()
            for input in self.session.inputs { self.session.removeInput(input) }
            if let device = device, let input = try? AVCaptureDeviceInput(device: device),
               self.session.canAddInput(input) {
                self.session.addInput(input)
            }
            if !self.outputsAdded {
                self.videoOutput.alwaysDiscardsLateVideoFrames = true
                self.videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
                self.videoOutput.setSampleBufferDelegate(self, queue: self.queue)
                if self.session.canAddOutput(self.videoOutput) { self.session.addOutput(self.videoOutput) }
                if self.session.canAddOutput(self.movieOutput) { self.session.addOutput(self.movieOutput) }
                self.outputsAdded = true
            }
            self.session.commitConfiguration()
            let name = device?.localizedName ?? "None"
            if device != nil {
                if !self.session.isRunning { self.session.startRunning() }
            } else if self.session.isRunning {
                self.session.stopRunning()
            }
            DispatchQueue.main.async {
                self.deviceName = name
                if device == nil { self.fps = 0; self.joints = []; self.bones = [] }
            }
        }
    }

    func startRecording(to url: URL) {
        queue.async {
            guard self.session.isRunning, !self.movieOutput.isRecording else { return }
            self.movieOutput.startRecording(to: url, recordingDelegate: self)
            DispatchQueue.main.async { self.isRecording = true }
        }
    }

    func stopRecording() {
        queue.async {
            if self.movieOutput.isRecording { self.movieOutput.stopRecording() }
        }
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL,
                    from connections: [AVCaptureConnection], error: Error?) {
        DispatchQueue.main.async {
            self.isRecording = false
            self.lastRecording = error == nil ? outputFileURL.lastPathComponent
                                              : "failed: \(error?.localizedDescription ?? "")"
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let hostClock = CMClockGetHostTimeClock()
        let sourceClock: CMClock = session.synchronizationClock ?? hostClock
        let hostTime = CMTimeGetSeconds(CMSyncConvertTime(pts, from: sourceClock, to: hostClock))
        latestHostTime = hostTime
        frameCount += 1

        if windowStart == 0 { windowStart = hostTime }
        windowFrames += 1
        var newFPS: Double?
        if hostTime - windowStart >= 1 {
            newFPS = Double(windowFrames) / (hostTime - windowStart)
            windowStart = hostTime
            windowFrames = 0
        }

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let w = CVPixelBufferGetWidth(pixelBuffer)
        let h = CVPixelBufferGetHeight(pixelBuffer)

        var newJoints: [CGPoint]?
        var newBones: [Bone] = []
        if frameCount % 2 == 0 {
            let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
            do {
                try handler.perform([poseRequest])
                poseNote = "ok, \(poseRequest.results?.count ?? -1) bodies"
            } catch {
                poseNote = "error: \(error.localizedDescription)"
            }
            var found: [CGPoint] = []
            if let observation = poseRequest.results?.first,
               let points = try? observation.recognizedPoints(.all) {
                func point(_ name: VNHumanBodyPoseObservation.JointName) -> CGPoint? {
                    guard let p = points[name], p.confidence > 0.3 else { return nil }
                    return CGPoint(x: p.location.x, y: 1 - p.location.y)
                }
                for (name, _) in points {
                    if let p = point(name) { found.append(p) }
                }
                for (index, pair) in CameraStream.skeleton.enumerated() {
                    if let a = point(pair.0), let b = point(pair.1) {
                        newBones.append(Bone(id: index, a: a, b: b))
                    }
                }
            }
            newJoints = found
            jointCount = found.count
        }

        if newFPS != nil || newJoints != nil {
            DispatchQueue.main.async {
                if let f = newFPS { self.fps = f }
                if let j = newJoints { self.joints = j; self.bones = newBones }
                if self.width != w { self.width = w }
                if self.height != h { self.height = h }
            }
        }
    }
}
