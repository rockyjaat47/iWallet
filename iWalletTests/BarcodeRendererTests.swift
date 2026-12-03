import UIKit
import Vision
import XCTest
@testable import iWallet

final class BarcodeRendererTests: XCTestCase {
    func testEverySupportedFormatRendersAnImage() throws {
        let samples: [(BarcodeFormat, String)] = [
            (.qr, "https://example.com/iwallet"),
            (.code128, "Membership 12345"),
            (.code39, "MEMBER-123"),
            (.ean13, "5901234123457"),
            (.ean8, "96385074"),
            (.upce, "04252614"),
            (.pdf417, "Ticket 12345"),
            (.aztec, "Ticket 12345"),
            (.dataMatrix, "MEMBER-123")
        ]

        for (format, payload) in samples {
            let image = try BarcodeRenderer.image(payload: payload, format: format)
            let raster = try XCTUnwrap(image.cgImage, "\(format)")
            XCTAssertGreaterThan(raster.width, 10, "\(format)")
            XCTAssertGreaterThan(raster.height, 10, "\(format)")
        }
    }

    func testRenderedSymbolsCanBeReadByVision() throws {
        let samples: [(BarcodeFormat, VNBarcodeSymbology, String)] = [
            (.qr, .qr, "iWallet QR 12345"),
            (.code128, .code128, "Membership 12345"),
            (.code39, .code39, "MEMBER-123"),
            (.ean13, .ean13, "5901234123457"),
            (.ean8, .ean8, "96385074"),
            (.pdf417, .pdf417, "Ticket 12345"),
            (.aztec, .aztec, "Ticket 12345"),
            (.dataMatrix, .dataMatrix, "MEMBER-123")
        ]

        for (format, symbology, payload) in samples {
            let image = try BarcodeRenderer.image(payload: payload, format: format)
            let raster = try XCTUnwrap(image.cgImage, "\(format)")
            let scanImage = try enlarged(raster)
            let request = VNDetectBarcodesRequest()
            request.symbologies = [symbology]
            try VNImageRequestHandler(cgImage: scanImage, options: [:]).perform([request])
            XCTAssertTrue(request.results?.contains { $0.payloadStringValue == payload } == true, "\(format)")
        }
    }

    func testInvalidPayloadsAreRejected() {
        XCTAssertThrowsError(try BarcodeRenderer.validate(payload: "", format: .qr))
        XCTAssertThrowsError(try BarcodeRenderer.validate(payload: "5901234123458", format: .ean13))
        XCTAssertThrowsError(try BarcodeRenderer.validate(payload: "04252615", format: .upce))
        XCTAssertThrowsError(try BarcodeRenderer.validate(payload: "ABC", format: .ean8))
    }

    private func enlarged(_ image: CGImage) throws -> CGImage {
        let context = try XCTUnwrap(CGContext(
            data: nil,
            width: image.width * 4,
            height: image.height * 4,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: 0
        ))
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: context.width, height: context.height))
        return try XCTUnwrap(context.makeImage())
    }
}
