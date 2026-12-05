import AVFoundation
import SwiftUI
import UIKit
import Vision
import VisionKit

/// Aperçu caméra qui ne lit que les QR codes : VisionKit (`DataScannerViewController`) quand
/// l'appareil le permet, sinon AVFoundation (`AVCaptureMetadataOutput`).
///
/// `onRaw` reçoit le contenu de chaque QR code vu (plusieurs fois tant qu'il reste dans le
/// cadre) ; `onUnavailable` : aucune caméra utilisable.
struct CameraPreview: View {
    var torch: Bool
    var onRaw: (String) -> Void
    var onTorchAvailable: (Bool) -> Void
    var onUnavailable: () -> Void

    var body: some View {
        Group {
            if DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
                VisionScanner(onRaw: onRaw, onUnavailable: onUnavailable)
            } else {
                MetadataScanner(onRaw: onRaw, onUnavailable: onUnavailable)
            }
        }
        .ignoresSafeArea()
        .onAppear { onTorchAvailable(Torch.available) }
        .onChange(of: torch, initial: true) { _, on in Torch.set(on) }
        .onDisappear { Torch.set(false) }
    }
}

/// La lampe de la caméra arrière, pilotée directement (le scanner de VisionKit n'en a pas).
private enum Torch {
    static var device: AVCaptureDevice? { AVCaptureDevice.default(for: .video) }

    static var available: Bool { device?.hasTorch ?? false }

    static func set(_ on: Bool) {
        guard let device, device.hasTorch, device.isTorchAvailable || !on else { return }
        guard (try? device.lockForConfiguration()) != nil else { return }
        device.torchMode = on ? .on : .off
        device.unlockForConfiguration()
    }
}

// MARK: - VisionKit

private struct VisionScanner: UIViewControllerRepresentable {
    var onRaw: (String) -> Void
    var onUnavailable: () -> Void

    func makeUIViewController(context: Context) -> VisionScannerController {
        let controller = VisionScannerController()
        controller.onRaw = onRaw
        controller.onUnavailable = onUnavailable
        return controller
    }

    func updateUIViewController(_ controller: VisionScannerController, context: Context) {
        controller.onRaw = onRaw
        controller.onUnavailable = onUnavailable
    }
}

/// Le scanner de VisionKit, posé dans un contrôleur qui le démarre à l'apparition et l'arrête à
/// la disparition : VisionKit refuse de démarrer avant que la vue soit à l'écran, et aucun
/// démarrage tardif ne peut rallumer la caméra une fois le scan quitté.
private final class VisionScannerController: UIViewController, DataScannerViewControllerDelegate {
    var onRaw: (String) -> Void = { _ in }
    var onUnavailable: () -> Void = {}

    private let scanner = DataScannerViewController(
        recognizedDataTypes: [.barcode(symbologies: [.qr])],
        qualityLevel: .balanced,
        recognizesMultipleItems: false,
        isHighFrameRateTrackingEnabled: false,
        isPinchToZoomEnabled: true,
        isGuidanceEnabled: false,
        isHighlightingEnabled: false
    )

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        scanner.delegate = self
        addChild(scanner)
        scanner.view.frame = view.bounds
        scanner.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(scanner.view)
        scanner.didMove(toParent: self)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        start()
        // Retour dans l'app : VisionKit a pu arrêter la caméra pendant l'arrière-plan
        NotificationCenter.default.addObserver(self, selector: #selector(resume), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    @objc private func resume() {
        guard viewIfLoaded?.window != nil else { return }
        start()
    }

    private func start() {
        guard !scanner.isScanning else { return }
        do { try scanner.startScanning() } catch { onUnavailable() }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        NotificationCenter.default.removeObserver(self, name: UIApplication.didBecomeActiveNotification, object: nil)
        scanner.stopScanning()
    }

    private func report(_ items: [RecognizedItem]) {
        for item in items {
            if case .barcode(let code) = item, let raw = code.payloadStringValue {
                onRaw(raw)
                return
            }
        }
    }

    func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
        report(addedItems)
    }

    func dataScanner(_ dataScanner: DataScannerViewController, didUpdate updatedItems: [RecognizedItem], allItems: [RecognizedItem]) {
        report(updatedItems)
    }

    /// La caméra a cessé d'être utilisable (prise par une autre app, restriction) : on le dit,
    /// plutôt que de laisser un aperçu noir.
    func dataScanner(_ dataScanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
        onUnavailable()
    }
}

// MARK: - AVFoundation (repli)

private struct MetadataScanner: UIViewControllerRepresentable {
    var onRaw: (String) -> Void
    var onUnavailable: () -> Void

    func makeUIViewController(context: Context) -> MetadataScannerController {
        let controller = MetadataScannerController()
        controller.onRaw = onRaw
        controller.onUnavailable = onUnavailable
        return controller
    }

    func updateUIViewController(_ controller: MetadataScannerController, context: Context) {
        controller.onRaw = onRaw
        controller.onUnavailable = onUnavailable
    }
}

/// Session de capture minimale : aperçu plein cadre et lecture des métadonnées QR.
///
/// Démarrage et arrêt passent par une même file série, hors du fil principal : ouvrir la caméra
/// bloque, et un arrêt ne peut pas doubler un démarrage (sur une file concurrente, un aller-retour
/// rapide pouvait laisser la caméra allumée).
private final class MetadataScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onRaw: (String) -> Void = { _ in }
    var onUnavailable: () -> Void = {}

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "dev.rustmusic.qr-capture")
    private var preview: AVCaptureVideoPreviewLayer?
    private var configured = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        configured = configure()
        guard configured else {
            // Signalé au tour suivant : la vue SwiftUI est en pleine construction
            DispatchQueue.main.async { self.onUnavailable() }
            return
        }
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        view.layer.addSublayer(layer)
        preview = layer
    }

    /// Branche la caméra (l'arrière, sinon l'avant) et la lecture des QR codes.
    private func configure() -> Bool {
        guard let device = AVCaptureDevice.default(for: .video)
                ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input)
        else { return false }
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { return false }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = output.availableMetadataObjectTypes.contains(.qr) ? [.qr] : []
        return true
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview?.frame = view.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        guard configured else { return }
        let session = session
        sessionQueue.async { if !session.isRunning { session.startRunning() } }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        let session = session
        sessionQueue.async { if session.isRunning { session.stopRunning() } }
    }

    nonisolated func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
        let raw = metadataObjects.lazy.compactMap { ($0 as? AVMetadataMachineReadableCodeObject)?.stringValue }.first
        guard let raw else { return }
        MainActor.assumeIsolated { onRaw(raw) }
    }
}
