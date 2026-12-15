import AVFoundation
import Combine
import CoreMedia
import FourStringsCore

/// One microphone: raw capture, level meter and live pitch.
final class AudioStream: NSObject, ObservableObject, AVCaptureAudioDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    let label: String

    @Published var deviceName = "None"
    @Published var levelDB: Double = -120
    @Published var frequency: Double = 0
    @Published var noteName = "--"
    @Published var cents: Double = 0
    @Published var clarity: Double = 0
    @Published var sampleRate: Double = 0

    private(set) var latestHostTime: Double = 0
    private(set) var pitchedFrames = 0
    private(set) var totalFrames = 0

    private let queue: DispatchQueue
    private let output = AVCaptureAudioDataOutput()
    private var outputAdded = false
    private var buffer: [Float] = []
    private var yin = YIN(sampleRate: 48_000)
    private let frameSize = 4096
    private let hop = 2048

    init(label: String) {
        self.label = label
        self.queue = DispatchQueue(label: "fourstrings.audio.\(label)")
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
            if !self.outputAdded {
                self.output.audioSettings = [
                    AVFormatIDKey: kAudioFormatLinearPCM,
                    AVLinearPCMBitDepthKey: 32,
                    AVLinearPCMIsFloatKey: true,
                    AVLinearPCMIsBigEndianKey: false,
                    AVLinearPCMIsNonInterleaved: false,
                    AVNumberOfChannelsKey: 1,
                ]
                self.output.setSampleBufferDelegate(self, queue: self.queue)
                if self.session.canAddOutput(self.output) { self.session.addOutput(self.output) }
                self.outputAdded = true
            }
            self.session.commitConfiguration()
            self.buffer.removeAll()
            let name = device?.localizedName ?? "None"
            if device != nil {
                if !self.session.isRunning { self.session.startRunning() }
            } else if self.session.isRunning {
                self.session.stopRunning()
            }
            DispatchQueue.main.async {
                self.deviceName = name
                if device == nil { self.levelDB = -120; self.noteName = "--"; self.frequency = 0 }
            }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard let format = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee,
              let block = CMSampleBufferGetDataBuffer(sampleBuffer) else { return }

        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let hostClock = CMClockGetHostTimeClock()
        let sourceClock: CMClock = session.synchronizationClock ?? hostClock
        latestHostTime = CMTimeGetSeconds(CMSyncConvertTime(pts, from: sourceClock, to: hostClock))

        var length = 0
        var pointer: UnsafeMutablePointer<Int8>?
        guard CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil,
                                          totalLengthOut: &length, dataPointerOut: &pointer) == kCMBlockBufferNoErr,
              let base = pointer, length > 0 else { return }

        let channels = max(1, Int(asbd.mChannelsPerFrame))
        let isFloat = asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0
        let bits = Int(asbd.mBitsPerChannel)
        let rate = asbd.mSampleRate

        if isFloat && bits == 32 {
            let count = length / MemoryLayout<Float>.size
            base.withMemoryRebound(to: Float.self, capacity: count) { p in
                var i = 0
                while i < count { buffer.append(p[i]); i += channels }
            }
        } else if !isFloat && bits == 16 {
            let count = length / MemoryLayout<Int16>.size
            base.withMemoryRebound(to: Int16.self, capacity: count) { p in
                var i = 0
                while i < count { buffer.append(Float(p[i]) / 32768); i += channels }
            }
        } else {
            return
        }

        if rate > 0 && rate != yin.sampleRate { yin.sampleRate = rate }

        while buffer.count >= frameSize {
            let frame = Array(buffer[0..<frameSize])
            buffer.removeFirst(hop)
            let rms = YIN.rms(frame)
            let db = Double(20 * log10(max(rms, 1e-6)))
            let estimate = yin.estimate(frame)
            totalFrames += 1
            if estimate != nil { pitchedFrames += 1 }
            DispatchQueue.main.async {
                self.sampleRate = rate
                self.levelDB = db
                if let e = estimate, e.frequency > 40, e.frequency < 2000 {
                    let n = PitchMath.nearest(frequency: e.frequency)
                    self.frequency = e.frequency
                    self.noteName = n.name
                    self.cents = n.cents
                    self.clarity = e.clarity
                } else {
                    self.noteName = "--"
                    self.clarity = 0
                }
            }
        }
    }
}
