import AVFoundation
import Photos
import SwiftUI
import UIKit

enum DualCamLayout: String, CaseIterable {
    case pip = "PiP"
    case split = "50/50"
}

enum PiPCorner: CaseIterable {
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight
}

@MainActor
final class DualCameraManager: ObservableObject {
    @Published var isSessionRunning = false
    @Published var isMultiCamSupported = AVCaptureMultiCamSession.isMultiCamSupported
    @Published var permissionGranted = false
    @Published var errorMessage: String?
    @Published var isCapturing = false
    @Published var flashMode: AVCaptureDevice.FlashMode = .off
    @Published var lastCapturedImage: UIImage?
    @Published var saveSuccessToast = false

    // User-configurable layout options
    @Published var layout: DualCamLayout = .pip
    @Published var isSwapped = false // false = Back main, Front PiP; true = Front main, Back PiP
    @Published var pipCorner: PiPCorner = .topLeft
    @Published var saveOriginalsToo = false

    let backPreviewLayer = AVCaptureVideoPreviewLayer()
    let frontPreviewLayer = AVCaptureVideoPreviewLayer()

    private let session = AVCaptureMultiCamSession()
    private let sessionQueue = DispatchQueue(label: "com.local.dualcam.sessionQueue")

    private var backDevice: AVCaptureDevice?
    private var frontDevice: AVCaptureDevice?
    private var backPhotoOutput = AVCapturePhotoOutput()
    private var frontPhotoOutput = AVCapturePhotoOutput()
    private var isConfigured = false

    private var activeProcessors: [UUID: DualCaptureCoordinator] = [:]

    init() {
        backPreviewLayer.videoGravity = .resizeAspectFill
        frontPreviewLayer.videoGravity = .resizeAspectFill
    }

    func checkPermissionsAndStart() {
        guard isMultiCamSupported else {
            errorMessage = "Thiết bị này không hỗ trợ mở 2 camera cùng lúc (AVCaptureMultiCamSession)."
            return
        }

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            permissionGranted = true
            startSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor in
                    guard let self else { return }
                    self.permissionGranted = granted
                    if granted {
                        self.startSession()
                    } else {
                        self.errorMessage = "Bạn chưa cấp quyền Camera. Hãy bật trong Cài đặt > DualCam."
                    }
                }
            }
        default:
            permissionGranted = false
            errorMessage = "Quyền Camera bị từ chối. Hãy bật trong Cài đặt > DualCam."
        }
    }

    func startSession() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.isConfigured {
                self.configureSession()
            }
            if self.isConfigured && !self.session.isRunning {
                self.session.startRunning()
                Task { @MainActor in
                    self.isSessionRunning = self.session.isRunning
                }
            }
        }
    }

    func stopSession() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.session.isRunning {
                self.session.stopRunning()
                Task { @MainActor in
                    self.isSessionRunning = false
                }
            }
        }
    }

    private func configureSession() {
        session.beginConfiguration()
        defer { session.commitConfiguration() }

        guard let backCam = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let frontCam = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) else {
            Task { @MainActor in
                self.errorMessage = "Không tìm thấy đủ camera trước và sau."
            }
            return
        }

        self.backDevice = backCam
        self.frontDevice = frontCam

        // Select multi-cam compatible formats (prefer 4:3 up to ~1920x1440 to stay within hardware bandwidth)
        configureBestMultiCamFormat(for: backCam)
        configureBestMultiCamFormat(for: frontCam)

        do {
            let backInput = try AVCaptureDeviceInput(device: backCam)
            let frontInput = try AVCaptureDeviceInput(device: frontCam)

            guard session.canAddInput(backInput), session.canAddInput(frontInput) else {
                Task { @MainActor in
                    self.errorMessage = "Không thể thêm đầu vào 2 camera cùng lúc."
                }
                return
            }

            session.addInputWithNoConnections(backInput)
            session.addInputWithNoConnections(frontInput)

            guard let backPort = backInput.ports(for: .video, sourceDeviceType: backCam.deviceType, sourceDevicePosition: .back).first,
                  let frontPort = frontInput.ports(for: .video, sourceDeviceType: frontCam.deviceType, sourceDevicePosition: .front).first else {
                Task { @MainActor in
                    self.errorMessage = "Không lấy được video port của camera."
                }
                return
            }

            // Photo outputs
            guard session.canAddOutput(backPhotoOutput), session.canAddOutput(frontPhotoOutput) else {
                Task { @MainActor in
                    self.errorMessage = "Không thể cấu hình đầu ra chụp ảnh kép."
                }
                return
            }

            session.addOutputWithNoConnections(backPhotoOutput)
            session.addOutputWithNoConnections(frontPhotoOutput)

            let backPhotoConn = AVCaptureConnection(inputPorts: [backPort], output: backPhotoOutput)
            if backPhotoConn.isVideoOrientationSupported {
                backPhotoConn.videoOrientation = .portrait
            }
            if session.canAddConnection(backPhotoConn) {
                session.addConnection(backPhotoConn)
            }

            let frontPhotoConn = AVCaptureConnection(inputPorts: [frontPort], output: frontPhotoOutput)
            if frontPhotoConn.isVideoOrientationSupported {
                frontPhotoConn.videoOrientation = .portrait
            }
            if frontPhotoConn.isVideoMirroringSupported {
                frontPhotoConn.automaticallyAdjustsVideoMirroring = false
                frontPhotoConn.isVideoMirrored = true
            }
            if session.canAddConnection(frontPhotoConn) {
                session.addConnection(frontPhotoConn)
            }

            // Preview layers
            backPreviewLayer.setSessionWithNoConnection(session)
            let backPreviewConn = AVCaptureConnection(inputPort: backPort, videoPreviewLayer: backPreviewLayer)
            if backPreviewConn.isVideoOrientationSupported {
                backPreviewConn.videoOrientation = .portrait
            }
            if session.canAddConnection(backPreviewConn) {
                session.addConnection(backPreviewConn)
            }

            frontPreviewLayer.setSessionWithNoConnection(session)
            let frontPreviewConn = AVCaptureConnection(inputPort: frontPort, videoPreviewLayer: frontPreviewLayer)
            if frontPreviewConn.isVideoOrientationSupported {
                frontPreviewConn.videoOrientation = .portrait
            }
            if frontPreviewConn.isVideoMirroringSupported {
                frontPreviewConn.automaticallyAdjustsVideoMirroring = false
                frontPreviewConn.isVideoMirrored = true
            }
            if session.canAddConnection(frontPreviewConn) {
                session.addConnection(frontPreviewConn)
            }

            isConfigured = true
        } catch {
            Task { @MainActor in
                self.errorMessage = "Lỗi khởi tạo camera: \(error.localizedDescription)"
            }
        }
    }

    private func configureBestMultiCamFormat(for device: AVCaptureDevice) {
        let multiCamFormats = device.formats.filter { $0.isMultiCamSupported }
        // Prefer 4:3 formats around 1440x1080 or 1920x1440, otherwise <= 1920 width
        let preferred = multiCamFormats
            .filter { format in
                let dims = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
                return dims.width <= 1920 && dims.height <= 1440
            }
            .sorted { a, b in
                let da = CMVideoFormatDescriptionGetDimensions(a.formatDescription)
                let db = CMVideoFormatDescriptionGetDimensions(b.formatDescription)
                let ratioA = abs(Double(da.width) / Double(max(1, da.height)) - (4.0 / 3.0))
                let ratioB = abs(Double(db.width) / Double(max(1, db.height)) - (4.0 / 3.0))
                if abs(ratioA - ratioB) > 0.05 {
                    return ratioA < ratioB
                }
                return (da.width * da.height) > (db.width * db.height)
            }
            .first

        guard let chosen = preferred ?? multiCamFormats.first else { return }

        do {
            try device.lockForConfiguration()
            device.activeFormat = chosen
            let frameDuration = CMTime(value: 1, timescale: 30)
            if chosen.videoSupportedFrameRateRanges.contains(where: { $0.maxFrameRate >= 30 && $0.minFrameRate <= 30 }) {
                device.activeVideoMinFrameDuration = frameDuration
                device.activeVideoMaxFrameDuration = frameDuration
            }
            device.unlockForConfiguration()
        } catch {
            // Fallback to default format if locking fails
        }
    }

    func toggleFlash() {
        switch flashMode {
        case .off: flashMode = .on
        case .on: flashMode = .auto
        case .auto: flashMode = .off
        @unknown default: flashMode = .off
        }
    }

    func captureDualPhoto() {
        guard !isCapturing, isConfigured else { return }
        isCapturing = true

        let currentLayout = layout
        let currentSwapped = isSwapped
        let currentCorner = pipCorner
        let currentFlash = flashMode
        let keepOriginals = saveOriginalsToo

        let requestId = UUID()
        let coordinator = DualCaptureCoordinator { [weak self] backImage, frontImage in
            Task { @MainActor in
                guard let self else { return }
                self.activeProcessors.removeValue(forKey: requestId)

                guard let backImage, let frontImage else {
                    self.isCapturing = false
                    self.errorMessage = "Không thể chụp đủ cả 2 camera. Hãy thử lại."
                    return
                }

                let composed = await Task.detached(priority: .userInitiated) {
                    ImageCompositor.compose(
                        backImage: backImage,
                        frontImage: frontImage,
                        layout: currentLayout,
                        isSwapped: currentSwapped,
                        pipCorner: currentCorner
                    )
                }.value

                self.lastCapturedImage = composed
                self.isCapturing = false

                self.saveToPhotoLibrary(composed: composed, back: keepOriginals ? backImage : nil, front: keepOriginals ? frontImage : nil)
            }
        }

        activeProcessors[requestId] = coordinator

        sessionQueue.async { [weak self] in
            guard let self else { return }

            let backSettings = AVCapturePhotoSettings()
            if self.backPhotoOutput.supportedFlashModes.contains(currentFlash) {
                backSettings.flashMode = currentFlash
            }
            let frontSettings = AVCapturePhotoSettings()

            self.backPhotoOutput.capturePhoto(with: backSettings, delegate: coordinator.backDelegate)
            self.frontPhotoOutput.capturePhoto(with: frontSettings, delegate: coordinator.frontDelegate)
        }
    }

    private func saveToPhotoLibrary(composed: UIImage, back: UIImage?, front: UIImage?) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { [weak self] status in
            guard status == .authorized || status == .limited else {
                Task { @MainActor in
                    self?.errorMessage = "Chưa có quyền lưu vào Thư viện Ảnh."
                }
                return
            }

            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: composed)
                if let back {
                    PHAssetChangeRequest.creationRequestForAsset(from: back)
                }
                if let front {
                    PHAssetChangeRequest.creationRequestForAsset(from: front)
                }
            } completionHandler: { [weak self] success, error in
                Task { @MainActor in
                    guard let self else { return }
                    if success {
                        self.saveSuccessToast = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                            self.saveSuccessToast = false
                        }
                    } else if let error {
                        self.errorMessage = "Lỗi lưu ảnh: \(error.localizedDescription)"
                    }
                }
            }
        }
    }
}

// MARK: - Dual Photo Delegate Coordinator

private final class DualCaptureCoordinator {
    lazy var backDelegate = SinglePhotoDelegate { [weak self] image in
        self?.handleResult(isBack: true, image: image)
    }

    lazy var frontDelegate = SinglePhotoDelegate { [weak self] image in
        self?.handleResult(isBack: false, image: image)
    }

    private let lock = NSLock()
    private var backImage: UIImage?
    private var frontImage: UIImage?
    private var backDone = false
    private var frontDone = false
    private let completion: (UIImage?, UIImage?) -> Void

    init(completion: @escaping (UIImage?, UIImage?) -> Void) {
        self.completion = completion
    }

    private func handleResult(isBack: Bool, image: UIImage?) {
        var shouldFinish = false
        var finalBack: UIImage?
        var finalFront: UIImage?

        lock.lock()
        if isBack {
            backImage = image
            backDone = true
        } else {
            frontImage = image
            frontDone = true
        }
        if backDone && frontDone {
            shouldFinish = true
            finalBack = backImage
            finalFront = frontImage
        }
        lock.unlock()

        if shouldFinish {
            completion(finalBack, finalFront)
        }
    }
}

private final class SinglePhotoDelegate: NSObject, AVCapturePhotoCaptureDelegate {
    private let onComplete: (UIImage?) -> Void

    init(onComplete: @escaping (UIImage?) -> Void) {
        self.onComplete = onComplete
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard error == nil, let data = photo.fileDataRepresentation(), let raw = UIImage(data: data) else {
            onComplete(nil)
            return
        }
        onComplete(raw.normalizedUp())
    }
}

extension UIImage {
    func normalizedUp() -> UIImage {
        if imageOrientation == .up { return self }
        UIGraphicsBeginImageContextWithOptions(size, false, scale)
        draw(in: CGRect(origin: .zero, size: size))
        let normalized = UIGraphicsGetImageFromCurrentImageContext()
        UIGraphicsEndImageContext()
        return normalized ?? self
    }
}
