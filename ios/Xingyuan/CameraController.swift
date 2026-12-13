import AVFoundation
import SwiftUI

/// 通话摄像头：全屏预览、前后切换、变焦/曝光/手电、5秒一帧 JPEG（长边720/质量72）。
final class CameraController: NSObject, ObservableObject {
    @Published var running = false
    @Published var front = true
    @Published var torchOn = false
    @Published var zoom: CGFloat = 1
    let session = AVCaptureSession()
    private let photoOutput = AVCapturePhotoOutput()
    private var device: AVCaptureDevice?
    private var photoContinuation: CheckedContinuation<String?, Never>?
    private var photoSettingsID: Int64?
    private let queue = DispatchQueue(label: "camera")

    func start() {
        AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
            guard granted, let self else { return }
            self.queue.async { self.configure(position: self.front ? .front : .back) }
        }
    }
    func stop() {
        queue.async { [weak self] in
            self?.session.stopRunning()
            Task { @MainActor in self?.running = false; self?.torchOn = false }
        }
    }
    func switchCamera() {
        front.toggle()
        queue.async { [weak self] in
            guard let self else { return }
            self.session.stopRunning()
            self.configure(position: self.front ? .front : .back)
        }
    }
    private func configure(position: AVCaptureDevice.Position) {
        session.beginConfiguration()
        session.sessionPreset = .hd1280x720
        session.inputs.forEach { session.removeInput($0) }
        guard let dev = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
              let input = try? AVCaptureDeviceInput(device: dev),
              session.canAddInput(input) else {
            session.commitConfiguration(); return
        }
        session.addInput(input)
        device = dev
        if !session.outputs.contains(photoOutput), session.canAddOutput(photoOutput) {
            session.addOutput(photoOutput)
        }
        session.commitConfiguration()
        session.startRunning()
        Task { @MainActor in running = true }
    }
    func setZoom(_ value: CGFloat) {
        zoom = value
        // Only unlock after a successful lock; unlocking an unlocked
        // device raises an NSException.
        guard let device, (try? device.lockForConfiguration()) != nil else { return }
        device.videoZoomFactor = min(max(value, 1), device.activeFormat.videoMaxZoomFactor)
        device.unlockForConfiguration()
    }
    func stepExposure(_ delta: Float) {
        guard let device, (try? device.lockForConfiguration()) != nil else { return }
        let target = min(max(device.exposureTargetBias + delta, device.minExposureTargetBias),
                         device.maxExposureTargetBias)
        device.setExposureTargetBias(target)
        device.unlockForConfiguration()
    }
    func setTorch(_ on: Bool) {
        guard let device, device.hasTorch,
              (try? device.lockForConfiguration()) != nil else { return }
        device.torchMode = on ? .on : .off
        device.unlockForConfiguration()
        torchOn = on
    }
    /// 抓一帧返回 data:image/jpeg;base64,...
    func captureFrame() async -> String? {
        guard running else { return nil }
        return await withCheckedContinuation { cont in
            // Capture on the session queue, one at a time. Calling
            // capturePhoto with no active video connection (session still
            // starting / just stopped) raises an NSException, so verify
            // the connection first instead of trusting `running`.
            queue.async { [weak self] in
                guard let self, self.session.isRunning, self.photoContinuation == nil,
                      let connection = self.photoOutput.connection(with: .video),
                      connection.isActive else {
                    cont.resume(returning: nil)
                    return
                }
                self.photoContinuation = cont
                let format: [String: Any]? =
                    self.photoOutput.availablePhotoCodecTypes.contains(.jpeg)
                    ? [AVVideoCodecKey: AVVideoCodecType.jpeg] : nil
                let settings = AVCapturePhotoSettings(format: format)
                self.photoSettingsID = settings.uniqueID
                self.photoOutput.capturePhoto(with: settings, delegate: self)
            }
        }
    }
}
extension CameraController: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        var result: String?
        if let data = photo.fileDataRepresentation(), let image = UIImage(data: data) {
            let maxSide: CGFloat = 720
            let scale = min(1, maxSide / max(image.size.width, image.size.height))
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let resized = UIGraphicsImageRenderer(size: size).image { _ in
                image.draw(in: CGRect(origin: .zero, size: size))
            }
            if let jpeg = resized.jpegData(compressionQuality: 0.72) {
                result = "data:image/jpeg;base64," + jpeg.base64EncodedString()
            }
        }
        guard photoSettingsID == photo.resolvedSettings.uniqueID else { return }
        let continuation = photoContinuation
        photoContinuation = nil
        photoSettingsID = nil
        continuation?.resume(returning: result)
    }
    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
                     error: Error?) {
        // Fires after didFinishProcessingPhoto (continuation already nil);
        // if capture failed before processing, resume here so the caller
        // is not left hanging and the next frame can proceed.
        guard photoSettingsID == resolvedSettings.uniqueID else { return }
        let continuation = photoContinuation
        photoContinuation = nil
        photoSettingsID = nil
        continuation?.resume(returning: nil)
    }
}

struct CameraPreview: UIViewRepresentable {
    var session: AVCaptureSession
    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }
    func updateUIView(_ uiView: PreviewView, context: Context) {}
    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
}

/// 语音电平波形（4条，对齐 VoiceLevelView）
struct VoiceLevelView: View {
    var level: Double
    var body: some View {
        TimelineView(.animation) { timeline in
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<4, id: \.self) { i in
                    let weights = [0.55, 1.0, 0.78, 0.42]
                    let wobble = 0.74 + 0.26 * sin(timeline.date.timeIntervalSince1970 / 0.15 + Double(i) * 1.7)
                    let factor = min(max(level * weights[i] * wobble, 0), 1)
                    Capsule().fill(Theme.accent.opacity(0.43 + 0.57 * factor))
                        .frame(width: 3, height: max(2, 14 * factor))
                }
            }.frame(width: 30, height: 14)
        }.accessibilityLabel("麦克风音量")
    }
}
