import AVFoundation
import UIKit
import Vision
import VisionKit

struct Barcode {
    let code: String, type: String
    var json: String { String(decoding: try! JSONEncoder().encode(["code": code, "type": type]), as: UTF8.self) }
    init(_ code: String, _ symbology: VNBarcodeSymbology) { self.code = code; type = symbology == .upce ? "upc_e" : "" }
}

struct ScanProblem: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

/// The iPhone's live barcode camera, shown full screen until it sees a food barcode.
final class BarcodeScanner: NSObject, DataScannerViewControllerDelegate {
    nonisolated static let kinds: [VNBarcodeSymbology] = [.ean13, .ean8, .upce]
    private var done: ((Result<Barcode?, ScanProblem>) -> Void)?
    private weak var screen: UIViewController?

    func scan(from root: UIViewController?, done: @escaping (Result<Barcode?, ScanProblem>) -> Void) {
        guard self.done == nil else { return done(.success(nil)) }
        guard let root, DataScannerViewController.isSupported else {
            return done(.failure(ScanProblem("There's no live scanner on this device. Take a photo of the barcode, or type the number.")))
        }
        AVCaptureDevice.requestAccess(for: .video) { ok in
            DispatchQueue.main.async {
                guard ok else { return done(.failure(ScanProblem("Mise can't use the camera. Turn it on in Settings, Apps, Mise, or type the number."))) }
                self.open(from: root, done)
            }
        }
    }

    private func open(from root: UIViewController, _ done: @escaping (Result<Barcode?, ScanProblem>) -> Void) {
        let camera = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: Self.kinds)], qualityLevel: .balanced, isHighlightingEnabled: true)
        camera.delegate = self
        camera.title = "Point at the barcode"
        camera.navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.finish(.success(nil)) })
        let nav = UINavigationController(rootViewController: camera)
        nav.modalPresentationStyle = .fullScreen
        nav.overrideUserInterfaceStyle = .dark
        self.done = done
        screen = nav
        root.present(nav, animated: true) {
            do { try camera.startScanning() }
            catch { self.finish(.failure(ScanProblem("The camera couldn't start. Try again, or type the number."))) }
        }
    }

    func dataScanner(_ scanner: DataScannerViewController, didAdd added: [RecognizedItem], allItems: [RecognizedItem]) {
        for case .barcode(let b) in added {
            guard let code = b.payloadStringValue else { continue }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            return finish(.success(Barcode(code, b.observation.symbology)))
        }
    }

    func dataScanner(_ scanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
        finish(.failure(ScanProblem("The camera stopped. Try again, or type the number.")))
    }

    private func finish(_ result: Result<Barcode?, ScanProblem>) {
        guard let done else { return }
        self.done = nil
        if let screen { screen.dismiss(animated: true) { done(result) } } else { done(result) }
    }

    /// Finds a barcode in a photo.
    nonisolated static func read(_ data: Data) -> Barcode? {
        let request = VNDetectBarcodesRequest()
        request.symbologies = kinds
        try? VNImageRequestHandler(data: data).perform([request])
        return request.results?.lazy.compactMap { r in r.payloadStringValue.map { Barcode($0, r.symbology) } }.first
    }
}
