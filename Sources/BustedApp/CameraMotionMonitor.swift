import Foundation
import AVFoundation
import CoreImage
import AppKit
import CoreGraphics
import Vision
import BustedCore

/// Built-in camera intrusion detector. ~640×480, tiered fps. Each processed
/// frame runs a reused `VNDetectFaceRectanglesRequest`; the largest face is
/// turned into a `FaceSample` (present, height fraction, yaw, pitch, count) and
/// fed to an `AttentionEngine` (graded leaky-integrator). Rejection lives on
/// the orientation + dwell + crowd axes, not on distance — see AttentionEngine.
///
/// Phase B: on candidate frames a `VNDetectHumanRectanglesRequest` sets
/// `personPresent`; that flag only warms the candidate fps / keeps the engine
/// alive, it can NEVER fire on its own — a trigger still requires a forward
/// face crossing the integrator.
///
/// Tiered fps: idle (~12 fps, no candidate face) drops the divisor low; once a
/// face is present we process at ~3 fps (candidate). Duty-cycled: the session
/// only runs while armed. Inference is skipped while the main display sleeps.
final class CameraMotionMonitor: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let session = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    private let queue = DispatchQueue(label: "com.busted.app.camera")
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    private let onMotion: @Sendable (CapturedImage?) -> Void
    private var engine: AttentionEngine!
    /// Held for the diagnostics line so the file mirrors the exact gazeScore /
    /// onAxis the engine sees (thresholds live in Core).
    private let config: AttentionConfig

    /// Reused Vision requests (allocated once; `perform` is the per-frame cost).
    private let faceRequest = VNDetectFaceRectanglesRequest()
    private let humanRequest = VNDetectHumanRectanglesRequest()
    /// Reused landmarks request, run only on candidate (face-present) frames to
    /// extract coarse 2D pupil-gaze. Allocated once; `perform` is the per-frame cost.
    private let landmarksRequest = VNDetectFaceLandmarksRequest()

    /// Tiered fps divisors over the camera's native ~30 fps. We process when
    /// `frameIndex % divisor == 0`. Idle samples sparsely (~2-3 fps) to save
    /// energy / green-light while the room is empty; once a candidate face or
    /// person appears we sample densely (~10 fps) so the dwell integrator reaches
    /// the threshold within the ~0.5-1.5 s target rather than ~3x slower.
    private let idleDivisor = 12       // ~2.5 fps sparse idle watch
    private let candidateDivisor = 3   // ~10 fps once a candidate is present
    private var divisor = 12

    /// Calibration logging: emit at most once every ~N seconds while a candidate
    /// face is present (and once at trigger), so the nearness ramp / pose
    /// availability can be field-calibrated without flooding the log.
    private let calibrationLogInterval: TimeInterval = 5
    private var lastCalibrationLog: Date?

    /// File diagnostics: `log show` does not surface NSLog from a duty-cycled
    /// camera session reliably, so we append a TSV line to a file we own. The
    /// handle is opened in `start()`, written only on the camera queue, closed in
    /// `stop()`. Rate-limited (≤ once / `diagFileInterval` s while a face is
    /// present) plus always one line at TRIGGER. Self-rotating at `diagMaxBytes`.
    private let diagFileInterval: TimeInterval = 5
    private var lastDiagFileWrite: Date?
    private var diagHandle: FileHandle?
    private var diagURL: URL?
    private let diagMaxBytes: UInt64 = 512 * 1024
    /// Allocated once (construction touches locale/calendar internals); only ever
    /// used on the camera queue inside writeDiag.
    private let diagDateFormatter = ISO8601DateFormatter()
    private let diagTrimToBytes: Int = 256 * 1024

    private var frameIndex = 0
    private var lastJPEG: Data?
    private(set) var isRunning = false

    init(attentionConfig: AttentionConfig,
         onMotion: @escaping @Sendable (CapturedImage?) -> Void) {
        self.onMotion = onMotion
        self.config = attentionConfig
        super.init()
        // Engine fires on the camera queue (feed is called there); hop to main
        // for the intrusion, mirroring the old onMotion path.
        self.engine = AttentionEngine(config: attentionConfig,
                                      onTrigger: { [weak self] in self?.handleTrigger() })
    }

    /// Snapshot of the frame currently being fed, so the TRIGGER diag line (which
    /// is emitted from the engine callback during `feed`) carries that frame's
    /// values. Written and read only on the camera queue.
    private var pendingDiag: DiagFields?

    private struct DiagFields {
        var height: Double
        var faceCount: Int
        var poseAvail: Bool
        var gazeAvail: Bool
        var gazeOffsetX: Double?
        var gazeOffsetY: Double?
        var gazeScore: Double?
        var onAxisApprox: Double
    }

    /// Invoked by the engine (on the camera queue) when score crosses the
    /// threshold past the dwell guard.
    private func handleTrigger() {
        let jpeg = lastJPEG
        NSLog("Busted camera: TRIGGER (score >= threshold, dwell elapsed)")
        if let f = pendingDiag { writeDiag(f, decision: "TRIGGER", at: Date()) }
        DispatchQueue.main.async { [onMotion] in
            onMotion(jpeg.map(CapturedImage.init(jpegData:)))
        }
    }

    func start() {
        queue.async { [weak self] in
            guard let self, !self.isRunning else { return }
            guard let device = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device),
                  self.session.canAddInput(input) else {
                NSLog("Busted: camera unavailable, continuing with input + presence")
                return
            }
            self.openDiag()
            self.session.beginConfiguration()
            // 720p: VGA cannot yield reliable pupils for coarse 2D gaze.
            self.session.sessionPreset = .hd1280x720
            self.session.addInput(input)
            self.output.videoSettings =
                [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            self.output.alwaysDiscardsLateVideoFrames = true
            self.output.setSampleBufferDelegate(self, queue: self.queue)
            if self.session.canAddOutput(self.output) { self.session.addOutput(self.output) }
            self.session.commitConfiguration()
            self.session.startRunning()
            self.isRunning = true
        }
    }

    func stop() {
        queue.async { [weak self] in
            guard let self, self.isRunning else { return }
            self.session.stopRunning()
            self.session.inputs.forEach { self.session.removeInput($0) }
            self.isRunning = false
            self.frameIndex = 0
            self.divisor = self.idleDivisor
            self.lastJPEG = nil
            self.lastCalibrationLog = nil
            self.lastDiagFileWrite = nil
            self.pendingDiag = nil
            self.closeDiag()
        }
    }

    /// Last captured frame as JPEG, for the show/evidence at trigger time.
    /// Must NOT be called from the camera queue — `queue.sync` would deadlock.
    func snapshotJPEG() -> Data? { queue.sync { lastJPEG } }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        // Tiered fps throttle: idle watches sparsely for an arriving face,
        // candidate drops to ~3 fps once a face is present (the engine
        // integrates over dwell, so high fps buys nothing).
        frameIndex &+= 1
        guard frameIndex % divisor == 0 else { return }

        // Guard: don't run inference while the main display sleeps (the user is
        // away / lid closed); saves energy and avoids spurious dark-frame work.
        if CGDisplayIsAsleep(CGMainDisplayID()) != 0 { return }

        let now = Date()
        let handler = VNImageRequestHandler(cvPixelBuffer: pb, options: [:])

        // Reused face request, synchronous on this queue (~5-15ms VGA on Apple Si).
        try? handler.perform([faceRequest])
        let faces = faceRequest.results ?? []

        // Pick the largest face (boundingBox.height is the nearness proxy).
        let largest = faces.max { $0.boundingBox.height < $1.boundingBox.height }
        let facePresent = largest != nil

        // Phase B: run human-rectangle detection ONLY when no face is detected —
        // this is the >1m person whose face is below the nearness ramp. It warms
        // the candidate fps tier so we sample densely as they approach, but it can
        // NEVER fire on its own (the engine never reads personPresent). When a
        // face is present it already drives everything, so skip the extra pass.
        var personPresent = false
        if !facePresent, (try? handler.perform([humanRequest])) != nil {
            personPresent = !(humanRequest.results ?? []).isEmpty
        }

        let candidate = facePresent || personPresent

        // Cache a JPEG only on candidate frames: lastJPEG is consumed only at
        // trigger time (which requires a face), so encoding empty idle frames is
        // pure waste.
        if candidate {
            let ciImage = CIImage(cvPixelBuffer: pb)
            if let cg = ciContext.createCGImage(ciImage, from: ciImage.extent) {
                let rep = NSBitmapImageRep(cgImage: cg)
                lastJPEG = rep.representation(using: NSBitmapImageRep.FileType.jpeg, properties: [NSBitmapImageRep.PropertyKey.compressionFactor: 0.6])
            }
        }

        // Coarse 2D pupil-gaze, only on candidate frames with a face. Reused
        // landmarks request; on any nil-gate the offset stays nil and Core falls
        // back to head-pose (Tier 2) or mere-presence (Tier 3) — iris-absence
        // must never fire alone.
        var gazeX: Double?
        var gazeY: Double?
        if let face = largest {
            (gazeX, gazeY) = gazeOffset(for: face, handler: handler)
        }

        let sample: FaceSample
        if let face = largest {
            sample = FaceSample(
                facePresent: true,
                faceHeightFraction: Double(face.boundingBox.height),
                yawRadians: face.yaw?.doubleValue,
                pitchRadians: face.pitch?.doubleValue,
                personPresent: personPresent,
                faceCount: faces.count,
                gazeOffsetX: gazeX,
                gazeOffsetY: gazeY)
        } else {
            sample = FaceSample(facePresent: false, faceHeightFraction: 0,
                                personPresent: personPresent, faceCount: 0)
        }

        // Next tier: dense candidate sampling while a face/person is present.
        divisor = candidate ? candidateDivisor : idleDivisor

        // Diagnostics fields mirror exactly what the engine computes from gaze/pose.
        let gazeScore = sample.gazeOffsetX.flatMap { gx in
            sample.gazeOffsetY.map { gy in
                max(0, 1 - hypot(gx, gy) / config.gazeRadiusThreshold)
            }
        }
        let poseAvail = sample.yawRadians != nil && sample.pitchRadians != nil
        let onAxisApprox = sample.facePresent
            ? onAxisDiag(yaw: sample.yawRadians, pitch: sample.pitchRadians,
                         gazeX: sample.gazeOffsetX, gazeY: sample.gazeOffsetY)
            : 0
        let diag = DiagFields(
            height: sample.faceHeightFraction,
            faceCount: sample.faceCount,
            poseAvail: poseAvail,
            gazeAvail: sample.gazeOffsetX != nil,
            gazeOffsetX: sample.gazeOffsetX,
            gazeOffsetY: sample.gazeOffsetY,
            gazeScore: gazeScore,
            onAxisApprox: onAxisApprox)
        pendingDiag = facePresent ? diag : nil

        // Low-rate calibration logging while a candidate face is present.
        if facePresent,
           lastCalibrationLog.map({ now.timeIntervalSince($0) >= calibrationLogInterval }) ?? true {
            lastCalibrationLog = now
            NSLog("Busted kamera kalibrasyon: h=%.3f faceCount=%d poz=%@ yaw=%@ pitch=%@ gaze=%@ gazeScore=%@ personPresent=%d",
                  sample.faceHeightFraction, sample.faceCount,
                  poseAvail ? "var" : "yok",
                  sample.yawRadians.map { String(format: "%.3f", $0) } ?? "nil",
                  sample.pitchRadians.map { String(format: "%.3f", $0) } ?? "nil",
                  sample.gazeOffsetX != nil ? "var" : "yok",
                  gazeScore.map { String(format: "%.3f", $0) } ?? "nil",
                  personPresent ? 1 : 0)
        }

        // File diagnostics: rate-limited candidate line (TRIGGER lines come from
        // the engine callback during feed, below).
        if facePresent,
           lastDiagFileWrite.map({ now.timeIntervalSince($0) >= diagFileInterval }) ?? true {
            lastDiagFileWrite = now
            writeDiag(diag, decision: "candidate", at: now)
        }

        engine.feed(sample, at: now)
    }

    // MARK: gaze extraction

    /// Coarse 2D pupil-gaze for the largest face. Returns (nil, nil) on any
    /// reliability gate so Core routes to pose/presence fallback (iris-absence
    /// never fires alone). Offsets ~[-0.5, 0.5], pupil vs eye-center over eye span.
    private func gazeOffset(for face: VNFaceObservation,
                            handler: VNImageRequestHandler) -> (Double?, Double?) {
        // Face too small (~>1m): pupils unreliable, skip extraction.
        if Double(face.boundingBox.height) < 0.12 { return (nil, nil) }
        landmarksRequest.inputFaceObservations = [face]
        guard (try? handler.perform([landmarksRequest])) != nil,
              let obs = landmarksRequest.results?.first,
              let lm = obs.landmarks,
              lm.confidence >= 0.5 else { return (nil, nil) }

        let left = eyeOffset(pupil: lm.leftPupil, eye: lm.leftEye)
        let right = eyeOffset(pupil: lm.rightPupil, eye: lm.rightEye)
        let resolved = [left, right].compactMap { $0 }
        guard !resolved.isEmpty else { return (nil, nil) }
        let n = Double(resolved.count)
        let ox = resolved.reduce(0) { $0 + $1.0 } / n
        let oy = resolved.reduce(0) { $0 + $1.1 } / n
        return (ox, oy)
    }

    /// One eye's pupil offset normalized by eye span, or nil if degenerate /
    /// squinting / closed (eyeHeight/eyeWidth < ~0.18) or pupil region empty.
    private func eyeOffset(pupil: VNFaceLandmarkRegion2D?,
                           eye: VNFaceLandmarkRegion2D?) -> (Double, Double)? {
        guard let pupil, let eye,
              pupil.pointCount > 0, eye.pointCount > 0 else { return nil }
        let ep = eye.normalizedPoints
        let pp = pupil.normalizedPoints
        let pupilX = Double(pp.reduce(0) { $0 + $1.x }) / Double(pp.count)
        let pupilY = Double(pp.reduce(0) { $0 + $1.y }) / Double(pp.count)
        let eyeCX = Double(ep.reduce(0) { $0 + $1.x }) / Double(ep.count)
        let eyeCY = Double(ep.reduce(0) { $0 + $1.y }) / Double(ep.count)
        let xs = ep.map { Double($0.x) }, ys = ep.map { Double($0.y) }
        guard let minX = xs.min(), let maxX = xs.max(),
              let minY = ys.min(), let maxY = ys.max() else { return nil }
        let eyeWidth = maxX - minX
        let eyeHeight = maxY - minY
        guard eyeWidth > 1e-6, eyeHeight > 1e-6,
              eyeHeight / eyeWidth >= 0.18 else { return nil }
        return ((pupilX - eyeCX) / eyeWidth, (pupilY - eyeCY) / eyeHeight)
    }

    /// Mirror of Core's onAxis 3-tier for the diagnostics column (NOT load-bearing
    /// for the decision; the engine remains the source of truth).
    private func onAxisDiag(yaw: Double?, pitch: Double?,
                            gazeX: Double?, gazeY: Double?) -> Double {
        func poseFactor(_ yaw: Double, _ pitch: Double) -> Double {
            let yawFactor = max(0, 1 - abs(yaw) / config.yawZeroRadians)
            let pitchDelta = abs(pitch - config.pitchPeakRadians)
            let pitchFactor = pitchDelta >= config.pitchBandRadians
                ? 0 : (1 - pitchDelta / config.pitchBandRadians)
            return yawFactor * pitchFactor
        }
        if let gx = gazeX, let gy = gazeY {
            let headOn = (yaw != nil && pitch != nil) ? poseFactor(yaw!, pitch!) : 1.0
            return headOn * max(0, 1 - hypot(gx, gy) / config.gazeRadiusThreshold)
        }
        if let yaw, let pitch {
            return min(config.gazeWhenUnknownButOnAxis, poseFactor(yaw, pitch))
        }
        return config.onAxisWhenPoseUnknown
    }

    // MARK: file diagnostics

    private func openDiag() {
        guard let base = try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true) else { return }
        let dir = base.appendingPathComponent("Busted", isDirectory: true)
        let url = dir.appendingPathComponent("camera-diag.log")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: url.path) {
                FileManager.default.createFile(atPath: url.path, contents: nil)
            }
            let h = try FileHandle(forWritingTo: url)
            h.seekToEndOfFile()
            self.diagHandle = h
            self.diagURL = url
        } catch {
            self.diagHandle = nil
            self.diagURL = nil
        }
    }

    private func closeDiag() {
        try? diagHandle?.close()
        diagHandle = nil
        diagURL = nil
    }

    /// Append one TSV line. Errors are swallowed (diagnostics must never crash the
    /// camera path). Self-rotates: when the file exceeds `diagMaxBytes`, keep the
    /// last `diagTrimToBytes`.
    private func writeDiag(_ f: DiagFields, decision: String, at date: Date) {
        guard let handle = diagHandle, let url = diagURL else { return }
        let iso = diagDateFormatter.string(from: date)
        func fmt(_ v: Double?) -> String { v.map { String(format: "%.4f", $0) } ?? "nil" }
        // Columns (TSV): iso, faceHeightFraction, faceCount, poseAvail, gazeAvail,
        // gazeOffsetX, gazeOffsetY, gazeScore, onAxis, score(integrator), decision.
        // `height` is the face-height FRACTION (the nearness-ramp calibration value),
        // not the pixel resolution. `score` is read at write time: for a candidate
        // line that is the integrator state entering this frame; for a TRIGGER line
        // it is post-reset (~0). decision carries the real signal.
        let line = [
            iso,
            String(format: "%.4f", f.height),
            String(f.faceCount),
            f.poseAvail ? "1" : "0",
            f.gazeAvail ? "1" : "0",
            fmt(f.gazeOffsetX),
            fmt(f.gazeOffsetY),
            fmt(f.gazeScore),
            String(format: "%.4f", f.onAxisApprox),
            String(format: "%.4f", engine.score),
            decision
        ].joined(separator: "\t") + "\n"
        guard let data = line.data(using: .utf8) else { return }
        try? handle.write(contentsOf: data)

        if let size = try? handle.offset(), size > diagMaxBytes {
            try? handle.close()
            self.diagHandle = nil
            if let full = try? Data(contentsOf: url) {
                let trimmed = full.suffix(diagTrimToBytes)
                try? trimmed.write(to: url)
            }
            if let h = try? FileHandle(forWritingTo: url) {
                h.seekToEndOfFile()
                self.diagHandle = h
            }
        }
    }
}
