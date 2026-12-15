import SwiftUI
import AVFoundation
import AppKit
import FourStringsCore

struct RootView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        TabView {
            CaptureTab().tabItem { Text("Cameras") }
            SoundTab().tabItem { Text("Microphones") }
            ScoreTab().tabItem { Text("Score") }
        }
        .padding(12)
    }
}

// MARK: - Cameras

struct CaptureTab: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(model.permission).font(.callout).foregroundStyle(.secondary)
            HStack(spacing: 12) {
                CameraPane(title: "Front", stream: model.cameraA, selection: $model.cameraAID)
                CameraPane(title: "Bow side", stream: model.cameraB, selection: $model.cameraBID)
            }
            HStack(spacing: 16) {
                Text(String(format: "Frame time difference on the shared clock: %.1f ms", model.cameraOffsetMS))
                    .monospacedDigit()
                Spacer()
                Text(model.recordingMessage).foregroundStyle(.secondary)
                Button(model.cameraA.isRecording || model.cameraB.isRecording ? "Stop recording" : "Record test clip") {
                    model.toggleRecording()
                }
                Button("Refresh devices") { model.refreshDevices() }
            }
        }
    }
}

struct CameraPane: View {
    let title: String
    @ObservedObject var stream: CameraStream
    @Binding var selection: String
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.headline)
                Picker("", selection: $selection) {
                    Text("None").tag("")
                    ForEach(model.videoChoices) { choice in
                        Text(choice.name).tag(choice.id)
                    }
                }
                .labelsHidden()
                .onChange(of: selection) { _, _ in model.applySelection() }
            }
            ZStack {
                Color.black
                PreviewView(session: stream.session)
                PoseOverlay(stream: stream)
            }
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            Text(String(format: "%@   %d x %d   %.1f fps   %d joints%@",
                        stream.deviceName, stream.width, stream.height, stream.fps, stream.joints.count,
                        stream.isRecording ? "   REC" : ""))
                .font(.caption).monospacedDigit().foregroundStyle(.secondary)
        }
    }
}

struct PreviewView: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspect
        view.layer = layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

struct PoseOverlay: View {
    @ObservedObject var stream: CameraStream

    var body: some View {
        Canvas { context, size in
            guard stream.width > 0, stream.height > 0 else { return }
            // Match the preview layer's aspect-fit rectangle.
            let videoAspect = CGFloat(stream.width) / CGFloat(stream.height)
            var rect = CGRect(origin: .zero, size: size)
            if size.width / size.height > videoAspect {
                let w = size.height * videoAspect
                rect = CGRect(x: (size.width - w) / 2, y: 0, width: w, height: size.height)
            } else {
                let h = size.width / videoAspect
                rect = CGRect(x: 0, y: (size.height - h) / 2, width: size.width, height: h)
            }
            func place(_ p: CGPoint) -> CGPoint {
                CGPoint(x: rect.minX + p.x * rect.width, y: rect.minY + p.y * rect.height)
            }
            for bone in stream.bones {
                var path = Path()
                path.move(to: place(bone.a))
                path.addLine(to: place(bone.b))
                context.stroke(path, with: .color(.green), lineWidth: 3)
            }
            for joint in stream.joints {
                let c = place(joint)
                context.fill(Path(ellipseIn: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8)),
                             with: .color(.yellow))
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Microphones

struct SoundTab: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Play open strings and long notes. The cleaner microphone shows higher clarity and steadier pitch.")
                .foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 16) {
                MicPane(title: "Microphone 1", stream: model.micA, selection: $model.micAID)
                MicPane(title: "Microphone 2", stream: model.micB, selection: $model.micBID)
            }
            Spacer()
        }
    }
}

struct MicPane: View {
    let title: String
    @ObservedObject var stream: AudioStream
    @Binding var selection: String
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.headline)
                Picker("", selection: $selection) {
                    Text("None").tag("")
                    ForEach(model.audioChoices) { choice in
                        Text(choice.name).tag(choice.id)
                    }
                }
                .labelsHidden()
                .onChange(of: selection) { _, _ in model.applySelection() }
            }
            Text(stream.noteName)
                .font(.system(size: 96, weight: .thin, design: .serif))
                .frame(maxWidth: .infinity, alignment: .center)
            Text(stream.noteName == "--" ? " " : String(format: "%+.0f cents   %.2f Hz", stream.cents, stream.frequency))
                .font(.title3).monospacedDigit()
                .frame(maxWidth: .infinity, alignment: .center)
            CentsMeter(cents: stream.noteName == "--" ? nil : stream.cents)
                .frame(height: 28)
            Text(String(format: "Level %.0f dB   Clarity %.2f   %.0f Hz sample rate",
                        stream.levelDB, stream.clarity, stream.sampleRate))
                .font(.caption).monospacedDigit().foregroundStyle(.secondary)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.gray.opacity(0.12)))
    }
}

struct CentsMeter: View {
    let cents: Double?

    var body: some View {
        Canvas { context, size in
            let mid = size.width / 2
            context.fill(Path(CGRect(x: 0, y: size.height / 2 - 1, width: size.width, height: 2)),
                         with: .color(.gray.opacity(0.4)))
            // In-tune zone: within 10 cents.
            let zone = size.width * 10 / 100
            context.fill(Path(CGRect(x: mid - zone, y: 4, width: zone * 2, height: size.height - 8)),
                         with: .color(.green.opacity(0.18)))
            context.fill(Path(CGRect(x: mid - 1, y: 0, width: 2, height: size.height)), with: .color(.gray))
            if let c = cents {
                let clamped = max(-50, min(50, c))
                let x = mid + CGFloat(clamped / 50) * (size.width / 2)
                let color: Color = abs(c) <= 10 ? .green : (abs(c) <= 25 ? .orange : .red)
                context.fill(Path(ellipseIn: CGRect(x: x - 7, y: size.height / 2 - 7, width: 14, height: 14)),
                             with: .color(color))
            }
        }
    }
}

// MARK: - Score

struct ScoreTab: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(model.scoreMessage).foregroundStyle(.secondary)
            if let score = model.score {
                let notes = score.notes
                Text(score.title.isEmpty ? "Untitled" : score.title)
                    .font(.system(size: 28, weight: .thin, design: .serif))
                Text("\(score.bars.count) bars   \(notes.count) notes   " +
                     "\(notes.filter { $0.fingering != nil }.count) fingerings   " +
                     "range \(PitchMath.name(midi: score.lowestMidi ?? 0)) to \(PitchMath.name(midi: score.highestMidi ?? 0))")
                    .monospacedDigit()
                List(score.bars, id: \.number) { bar in
                    HStack(alignment: .top) {
                        Text("\(bar.number)").frame(width: 32, alignment: .trailing).foregroundStyle(.secondary)
                        Text(bar.notes.map { note in
                            var s = note.name
                            if let f = note.fingering { s += "(\(f))" }
                            if note.bow == .down { s = "\u{2293}" + s }
                            if note.bow == .up { s = "V" + s }
                            return s
                        }.joined(separator: " "))
                        .font(.system(.body, design: .monospaced))
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }
}
