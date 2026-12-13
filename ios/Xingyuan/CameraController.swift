import AVFoundation
import SwiftUI
final class CameraController: ObservableObject {
    @Published var running = false
    @Published var front = true
    @Published var torchOn = false
    @Published var zoom: CGFloat = 1
    let session = AVCaptureSession()
    func start() { running = true }
    func stop() { running = false }
    func switchCamera() { front.toggle() }
    func setZoom(_ v: CGFloat) { zoom = v }
    func stepExposure(_ d: Float) {}
    func setTorch(_ on: Bool) { torchOn = on }
    func captureFrame() async -> String? { nil }
}
struct CameraPreview: View { var session: AVCaptureSession; var body: some View { Color.black } }
struct VoiceLevelView: View { var level: Double; var body: some View { Color.clear.frame(width: 30, height: 14) } }
