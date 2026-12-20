@preconcurrency import AVFoundation
import CoreVideo
import Foundation
import SwiftUI
import UIKit

struct CalibratedLED: Identifiable, Codable, Sendable {
    var id: Int { index }
    let index: Int
    let x: Int
    let y: Int
    let gridRows: Int
    let intensity: Int
}

private final class CalibrationFrameStore: @unchecked Sendable {
    private let lock = NSLock()
    private var latestGrid: CalibrationGrid?
    private var baselineGrid: CalibrationGrid?
    private var peak: CalibrationPeak?

    func process(_ grid: CalibrationGrid) {
        lock.lock()
        defer { lock.unlock() }
        latestGrid = grid
        if let baselineGrid {
            peak = grid.brightestDifference(from: baselineGrid)
        }
    }

    func captureBaseline() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let latestGrid else { return false }
        baselineGrid = latestGrid
        peak = CalibrationPeak(x: 0, y: 0, rows: latestGrid.rows, intensity: 0)
        return true
    }

    func latestPeak() -> CalibrationPeak? {
        lock.lock()
        defer { lock.unlock() }
        return peak
    }

    func clearBaseline() {
        lock.lock()
        defer { lock.unlock() }
        baselineGrid = nil
        peak = nil
    }
}

private final class CalibrationVideoOutput: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let store: CalibrationFrameStore

    init(store: CalibrationFrameStore) {
        self.store = store
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer),
              let grid = CalibrationGrid.make(
                pixels: baseAddress,
                width: CVPixelBufferGetWidth(pixelBuffer),
                height: CVPixelBufferGetHeight(pixelBuffer),
                bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer)
              ) else { return }
        store.process(grid)
    }
}

@MainActor
final class CameraCalibrationManager: NSObject, ObservableObject {
    @Published private(set) var authorizationStatus: AVAuthorizationStatus
    @Published private(set) var points: [CalibratedLED] = []
    @Published private(set) var calibrationError: String?
    @Published private(set) var status = "Point the rear camera at the garland and keep the phone still."
    @Published private(set) var isCalibrating = false
    @Published private(set) var latestPeak: CalibrationPeak?
    @Published private(set) var repeatedGridCellCount = 0
    let captureSession = AVCaptureSession()

    private let frameStore = CalibrationFrameStore()
    private let videoQueue = DispatchQueue(label: "gyvertwink.camera.frames", qos: .userInitiated)
    private var videoOutput: AVCaptureVideoDataOutput?
    private var videoDelegate: CalibrationVideoOutput?
    private var calibrationTask: Task<Void, Never>?
    private var previousIdleTimerDisabled: Bool?

    override init() {
        authorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
        super.init()
    }

    func requestAccess() async {
        let granted: Bool
        if authorizationStatus == .notDetermined {
            granted = await AVCaptureDevice.requestAccess(for: .video)
        } else {
            granted = authorizationStatus == .authorized
        }
        authorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
        guard granted else {
            calibrationError = "Camera permission is unavailable. Enable Camera access for GyverTwink in iOS Settings."
            return
        }
        configureSession()
    }

    func startCalibration(ledCount: Int, controller: GyverTwinkController, deviceIP: String) {
        guard !isCalibrating else { return }
        guard (1...500).contains(ledCount) else {
            calibrationError = "The controller reported no supported LEDs. Set the LED count between 1 and 500 before calibration."
            return
        }
        guard captureSession.isRunning else {
            calibrationError = "Camera is not running. Grant camera access and retry."
            return
        }

        calibrationTask?.cancel()
        points = []
        repeatedGridCellCount = 0
        latestPeak = nil
        calibrationError = nil
        isCalibrating = true
        setScreenSleepDisabled(true)
        status = "Starting ESP8266 calibration; keep the camera fixed."
        frameStore.clearBaseline()
        controller.startCalibration()

        calibrationTask = Task { [weak self] in
            guard let self else { return }
            do {
                // Android waits 2 seconds, then takes its baseline on the next 400 ms scan tick.
                try await Task.sleep(nanoseconds: 2_400_000_000)
                guard !Task.isCancelled, frameStore.captureBaseline() else {
                    throw CalibrationError.noCameraFrames
                }
                status = "Baseline captured. Detecting each pulsed LED…"
                controller.calibrateLED(index: 0, x: 0, y: 0)

                for nextLED in 1...ledCount {
                    try await Task.sleep(nanoseconds: 400_000_000)
                    guard !Task.isCancelled, let peak = frameStore.latestPeak() else {
                        throw CalibrationError.noDetection
                    }
                    latestPeak = peak
                    let detected = CalibratedLED(
                        index: nextLED - 1,
                        x: peak.x,
                        y: peak.y,
                        gridRows: peak.rows,
                        intensity: peak.intensity
                    )
                    if points.contains(where: { $0.x == peak.x && $0.y == peak.y }) {
                        repeatedGridCellCount += 1
                    }
                    points.append(detected)
                    controller.calibrateLED(index: nextLED, x: peak.x, y: peak.y)
                    if peak.intensity == 0 {
                        status = "LED \(nextLED) of \(ledCount): no brightness change detected."
                    } else if repeatedGridCellCount > 0 {
                        status = "Detected LED \(nextLED) of \(ledCount) · repeated grid cell; hold camera still."
                    } else {
                        status = "Detected LED \(nextLED) of \(ledCount) · grid (\(peak.x), \(peak.y))"
                    }
                }

                try await Task.sleep(nanoseconds: 400_000_000)
                controller.finishCalibration()
                saveCalibration(deviceIP: deviceIP)
                status = "Calibration complete: \(points.count) LEDs mapped."
                isCalibrating = false
                setScreenSleepDisabled(false)
            } catch is CancellationError {
                controller.finishCalibration()
                status = "Calibration cancelled."
                isCalibrating = false
                setScreenSleepDisabled(false)
            } catch {
                controller.finishCalibration()
                calibrationError = error.localizedDescription
                status = "Calibration stopped."
                isCalibrating = false
                setScreenSleepDisabled(false)
            }
        }
    }

    func cancelCalibration(controller: GyverTwinkController) {
        calibrationTask?.cancel()
        setScreenSleepDisabled(false)
        if !isCalibrating { controller.finishCalibration() }
    }

    func stop() {
        calibrationTask?.cancel()
        setScreenSleepDisabled(false)
        if captureSession.isRunning {
            videoQueue.async { [captureSession] in captureSession.stopRunning() }
        }
    }

    private func setScreenSleepDisabled(_ disabled: Bool) {
        if disabled {
            guard previousIdleTimerDisabled == nil else { return }
            previousIdleTimerDisabled = UIApplication.shared.isIdleTimerDisabled
            UIApplication.shared.isIdleTimerDisabled = true
        } else if let previousIdleTimerDisabled {
            UIApplication.shared.isIdleTimerDisabled = previousIdleTimerDisabled
            self.previousIdleTimerDisabled = nil
        }
    }

    private func configureSession() {
        guard videoOutput == nil else { return }
        captureSession.beginConfiguration()
        captureSession.sessionPreset = .hd1280x720
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: camera),
              captureSession.canAddInput(input) else {
            captureSession.commitConfiguration()
            calibrationError = "No usable rear camera is available."
            return
        }
        captureSession.addInput(input)

        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        let delegate = CalibrationVideoOutput(store: frameStore)
        output.setSampleBufferDelegate(delegate, queue: videoQueue)
        guard captureSession.canAddOutput(output) else {
            captureSession.commitConfiguration()
            calibrationError = "Unable to configure the camera frame output."
            return
        }
        captureSession.addOutput(output)
        if let connection = output.connection(with: .video), connection.isVideoOrientationSupported {
            connection.videoOrientation = .portrait
        }
        if let connection = captureSession.connections.first(where: { $0.inputPorts.contains(where: { $0.mediaType == .video }) }),
           connection.isVideoOrientationSupported {
            connection.videoOrientation = .portrait
        }
        videoOutput = output
        videoDelegate = delegate
        captureSession.commitConfiguration()
        videoQueue.async { [captureSession] in captureSession.startRunning() }
    }

    private func saveCalibration(deviceIP: String) {
        guard let data = try? JSONEncoder().encode(points) else {
            calibrationError = "Could not save calibration data."
            return
        }
        UserDefaults.standard.set(data, forKey: "GyverTwink.calibration.\(deviceIP)")
    }
}

private enum CalibrationError: LocalizedError {
    case noCameraFrames
    case noDetection

    var errorDescription: String? {
        switch self {
        case .noCameraFrames: "No camera frames arrived. Check camera permission and retry."
        case .noDetection: "No LED brightness measurements were available."
        }
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> CameraPreviewView {
        let view = CameraPreviewView()
        view.videoPreviewLayer.session = session
        view.videoPreviewLayer.videoGravity = .resizeAspect
        if let connection = view.videoPreviewLayer.connection, connection.isVideoOrientationSupported {
            connection.videoOrientation = .portrait
        }
        return view
    }

    func updateUIView(_ uiView: CameraPreviewView, context: Context) {}
}

final class CameraPreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var videoPreviewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
}

struct CameraCalibrationView: View {
    let deviceIP: String
    let controller: GyverTwinkController
    @StateObject private var manager = CameraCalibrationManager()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                ZStack(alignment: .topLeading) {
                    CameraPreview(session: manager.captureSession)
                    ForEach(manager.points) { point in
                        let aspectRatio: CGFloat = 720.0 / 1280.0
                        let imageSize = geometry.size.width / geometry.size.height > aspectRatio
                            ? CGSize(width: geometry.size.height * aspectRatio, height: geometry.size.height)
                            : CGSize(width: geometry.size.width, height: geometry.size.width / aspectRatio)
                        let imageOrigin = CGPoint(
                            x: (geometry.size.width - imageSize.width) / 2,
                            y: (geometry.size.height - imageSize.height) / 2
                        )
                        let x = imageOrigin.x + imageSize.width * CGFloat(point.x) / 59
                        let y = imageOrigin.y + imageSize.height * CGFloat(point.y) / CGFloat(max(1, point.gridRows - 1))
                        VStack(spacing: 1) {
                            Circle().stroke(.yellow, lineWidth: 2).frame(width: 19, height: 19)
                            Text("\(point.index + 1)")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 3)
                                .background(.yellow, in: Capsule())
                        }
                        .position(x: x, y: y)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(manager.points.count) / \(controller.selectedDevice?.settings?.ledCount ?? 0) LEDs")
                            .font(.headline)
                        Text(manager.status).font(.caption)
                        if manager.repeatedGridCellCount > 0 {
                            Text("\(manager.repeatedGridCellCount) repeated grid-cell detections; Android’s 60-column map allows them.")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                        if let peak = manager.latestPeak {
                            Text("Grid: (\(peak.x), \(peak.y)) · change \(peak.intensity)")
                                .font(.caption2.monospaced())
                        }
                        if let error = manager.calibrationError {
                            Text(error).font(.caption).foregroundStyle(.red)
                        }
                    }
                    .padding(12)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                    .padding()

                    VStack {
                        Spacer()
                        HStack {
                            if manager.isCalibrating {
                                Button("Cancel") {
                                    manager.cancelCalibration(controller: controller)
                                }
                                .buttonStyle(.bordered)
                            } else if manager.points.isEmpty {
                                Button("Start automatic calibration") {
                                    guard let count = controller.selectedDevice?.settings?.ledCount else { return }
                                    manager.startCalibration(ledCount: count, controller: controller, deviceIP: deviceIP)
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(manager.authorizationStatus != .authorized)
                            } else {
                                Button("Retry") {
                                    guard let count = controller.selectedDevice?.settings?.ledCount else { return }
                                    manager.startCalibration(ledCount: count, controller: controller, deviceIP: deviceIP)
                                }
                                .buttonStyle(.borderedProminent)
                            }
                        }
                        .padding(.bottom, 24)
                    }
                    .frame(maxWidth: .infinity)
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
            }
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle("Automatic Calibration")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        manager.cancelCalibration(controller: controller)
                        dismiss()
                    }
                }
            }
            .task { await manager.requestAccess() }
            .onDisappear { manager.stop() }
        }
    }
}
