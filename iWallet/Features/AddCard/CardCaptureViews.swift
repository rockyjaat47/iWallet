import AVFoundation
import SwiftUI
import UIKit
import VisionKit

private extension BarcodeFormat {
    var metadataType: AVMetadataObject.ObjectType {
        switch self {
        case .qr: .qr
        case .code128: .code128
        case .code39: .code39
        case .ean13: .ean13
        case .ean8: .ean8
        case .upce: .upce
        case .pdf417: .pdf417
        case .aztec: .aztec
        case .dataMatrix: .dataMatrix
        }
    }
}

struct LiveBarcodeCapture: View {
    let complete: (Result<CapturedBarcode, Error>?) -> Void

    var body: some View {
        NavigationStack {
            ZStack {
                BarcodeCamera(complete: complete)
                    .ignoresSafeArea(edges: .bottom)
                    .accessibilityHidden(true)
                VStack {
                    Spacer()
                    Text("Center a QR code or barcode in the camera.")
                        .font(.callout.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(.regularMaterial, in: Capsule())
                        .padding()
                }
            }
            .background(.black)
            .navigationTitle("Scan Barcode")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { complete(nil) }
                }
            }
        }
    }
}

private struct BarcodeCamera: UIViewControllerRepresentable {
    let complete: (Result<CapturedBarcode, Error>?) -> Void

    func makeUIViewController(context: Context) -> CaptureController { CaptureController(complete: complete) }
    func updateUIViewController(_ uiViewController: CaptureController, context: Context) {}

    final class CaptureController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
        private let complete: (Result<CapturedBarcode, Error>?) -> Void
        private let session = AVCaptureSession()
        private let sessionQueue = DispatchQueue(label: "iWallet.barcodeCapture")
        private lazy var previewLayer = AVCaptureVideoPreviewLayer(session: session)
        private var finished = false
        private var configured = false

        init(complete: @escaping (Result<CapturedBarcode, Error>?) -> Void) {
            self.complete = complete
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { return nil }

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .black
            configureSession()
            previewLayer.videoGravity = .resizeAspectFill
            view.layer.insertSublayer(previewLayer, at: 0)
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            previewLayer.frame = view.bounds
            guard let orientation = view.window?.windowScene?.interfaceOrientation,
                  let connection = previewLayer.connection else { return }
            let angle: CGFloat
            switch orientation {
            case .portrait: angle = 90
            case .portraitUpsideDown: angle = 270
            case .landscapeLeft: angle = 180
            case .landscapeRight: angle = 0
            default: return
            }
            if connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            if configured {
                sessionQueue.async { [session] in session.startRunning() }
            } else {
                finish(.failure(CardCaptureError.cameraUnavailable))
            }
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            sessionQueue.async { [session] in session.stopRunning() }
        }

        private func configureSession() {
            guard let camera = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) else { return }
            let output = AVCaptureMetadataOutput()
            session.beginConfiguration()
            defer { session.commitConfiguration() }
            session.addInput(input)
            guard session.canAddOutput(output) else { return }
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            let available = output.availableMetadataObjectTypes
            let types = BarcodeFormat.allCases.map(\.metadataType).filter { available.contains($0) }
            guard !types.isEmpty else { return }
            output.metadataObjectTypes = types
            configured = true
        }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
            for case let code as AVMetadataMachineReadableCodeObject in metadataObjects {
                guard let value = code.stringValue, !value.isEmpty,
                      let format = BarcodeFormat.allCases.first(where: { $0.metadataType == code.type }) else { continue }
                finish(.success(CapturedBarcode(payload: value, format: format)))
                return
            }
        }

        private func finish(_ result: Result<CapturedBarcode, Error>) {
            guard !finished else { return }
            finished = true
            complete(result)
        }
    }
}

struct CardPhotoCamera: UIViewControllerRepresentable {
    let complete: (Result<Data, Error>?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(complete: complete) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let controller = UIImagePickerController()
        controller.sourceType = .camera
        controller.cameraCaptureMode = .photo
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let complete: (Result<Data, Error>?) -> Void

        init(complete: @escaping (Result<Data, Error>?) -> Void) { self.complete = complete }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { complete(nil) }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            guard let photo = info[.originalImage] as? UIImage, let jpeg = photo.jpegData(compressionQuality: 0.96) else {
                complete(.failure(CardCaptureError.unreadableImage))
                return
            }
            complete(.success(jpeg))
        }
    }
}

struct CardDocumentCamera: UIViewControllerRepresentable {
    let complete: (Result<[Data], Error>?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(complete: complete) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let complete: (Result<[Data], Error>?) -> Void

        init(complete: @escaping (Result<[Data], Error>?) -> Void) { self.complete = complete }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { complete(nil) }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            complete(.failure(error))
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            guard scan.pageCount <= 2 else {
                complete(.failure(CardCaptureError.tooManySides))
                return
            }
            let photos = (0..<scan.pageCount).compactMap { scan.imageOfPage(at: $0).jpegData(compressionQuality: 0.95) }
            guard !photos.isEmpty, photos.count == scan.pageCount else {
                complete(.failure(CardCaptureError.unreadableImage))
                return
            }
            complete(.success(photos))
        }
    }
}
