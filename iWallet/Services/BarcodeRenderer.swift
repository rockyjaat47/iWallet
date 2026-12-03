import CoreImage
import UIKit

/// Produces opaque, pixel-aligned artwork with the required quiet zones.
enum BarcodeRenderer {
    enum RenderingError: LocalizedError {
        case empty, unsupportedCharacters, wrongLength, checksum, tooLong, unavailable

        var errorDescription: String? {
            switch self {
            case .empty: String(localized: "Enter a barcode value.")
            case .unsupportedCharacters: String(localized: "The barcode value contains characters this format cannot encode.")
            case .wrongLength: String(localized: "Check the number of digits required by this barcode format.")
            case .checksum: String(localized: "The barcode check digit or UPC-E number system is invalid.")
            case .tooLong: String(localized: "This value is too long for the selected barcode format.")
            case .unavailable: String(localized: "This barcode could not be generated. Try a shorter value or another format.")
            }
        }
    }

    private static let context = CIContext(options: [.cacheIntermediates: false])

    static func validate(payload: String, format: BarcodeFormat) throws {
        _ = try image(payload: payload, format: format)
    }

    static func image(payload: String, format: BarcodeFormat) throws -> UIImage {
        guard !payload.isEmpty else { throw RenderingError.empty }
        guard payload.utf8.count <= 8_192 else { throw RenderingError.tooLong }
        switch format {
        case .qr: return try coreImage(payload, filter: "CIQRCodeGenerator", border: 4)
        case .code128:
            guard payload.utf8.allSatisfy({ $0 <= 127 }) else { throw RenderingError.unsupportedCharacters }
            return try coreImage(payload, filter: "CICode128BarcodeGenerator", border: 10)
        case .pdf417: return try coreImage(payload, filter: "CIPDF417BarcodeGenerator", border: 4)
        case .aztec: return try coreImage(payload, filter: "CIAztecCodeGenerator", border: 4)
        case .code39: return try linearImage(try code39(payload), quiet: 10)
        case .ean13: return try linearImage(try ean13(payload), quiet: 11)
        case .ean8: return try linearImage(try ean8(payload), quiet: 7)
        case .upce: return try linearImage(try upce(payload), quiet: 9)
        case .dataMatrix:
            let matrix = try DataMatrix(payload)
            return try raster(width: matrix.size, height: matrix.size, quiet: 2) { x, y in
                matrix.modules[y * matrix.size + x]
            }
        }
    }

    private static func coreImage(_ payload: String, filter name: String, border: Int) throws -> UIImage {
        var parameters: [String: Any] = ["inputMessage": Data(payload.utf8)]
        if name == "CIQRCodeGenerator" { parameters["inputCorrectionLevel"] = "M" }
        if name == "CICode128BarcodeGenerator" {
            parameters["inputQuietSpace"] = 0
            parameters["inputBarcodeHeight"] = 56
        }
        guard let output = CIFilter(name: name, parameters: parameters)?.outputImage,
              !output.extent.isEmpty, !output.extent.isInfinite else { throw RenderingError.unavailable }
        let bounds = output.extent.integral.insetBy(dx: -CGFloat(border), dy: -CGFloat(border))
        let white = CIImage(color: .white).cropped(to: bounds)
        guard let image = context.createCGImage(output.composited(over: white), from: bounds) else {
            throw RenderingError.unavailable
        }
        return UIImage(cgImage: image)
    }

    private static func raster(width: Int, height: Int, quiet: Int, dark: (Int, Int) -> Bool) throws -> UIImage {
        let paddedWidth = width + 2 * quiet
        let paddedHeight = height + 2 * quiet
        var pixels = [UInt8](repeating: 255, count: paddedWidth * paddedHeight)
        for y in 0..<height {
            for x in 0..<width where dark(x, y) {
                pixels[(y + quiet) * paddedWidth + x + quiet] = 0
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(width: paddedWidth, height: paddedHeight, bitsPerComponent: 8,
                                  bitsPerPixel: 8, bytesPerRow: paddedWidth,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [], provider: provider,
                                  decode: nil, shouldInterpolate: false, intent: .defaultIntent) else {
            throw RenderingError.unavailable
        }
        return UIImage(cgImage: image)
    }

    private static func linearImage(_ modules: String, quiet: Int) throws -> UIImage {
        let bars = modules.map { $0 == "1" }
        return try raster(width: bars.count, height: 56, quiet: quiet) { x, _ in bars[x] }
    }

    private static func code39(_ payload: String) throws -> String {
        let alphabet = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ-. $/+%*")
        let patterns = [
            0x034, 0x121, 0x061, 0x160, 0x031, 0x130, 0x070, 0x025, 0x124, 0x064,
            0x109, 0x049, 0x148, 0x019, 0x118, 0x058, 0x00D, 0x10C, 0x04C, 0x01C,
            0x103, 0x043, 0x142, 0x013, 0x112, 0x052, 0x007, 0x106, 0x046, 0x016,
            0x181, 0x0C1, 0x1C0, 0x091, 0x190, 0x0D0, 0x085, 0x184, 0x0C4, 0x0A8,
            0x0A2, 0x08A, 0x02A, 0x094
        ]
        guard payload.count <= 80 else { throw RenderingError.tooLong }
        guard !payload.contains("*") else { throw RenderingError.unsupportedCharacters }
        let characters = try ("*" + payload + "*").map { character -> String in
            guard let index = alphabet.firstIndex(of: character) else { throw RenderingError.unsupportedCharacters }
            return (0..<9).map { element in
                let width = patterns[index] & (1 << (8 - element)) == 0 ? 1 : 3
                return String(repeating: element.isMultiple(of: 2) ? "1" : "0", count: width)
            }.joined()
        }
        return characters.joined(separator: "0")
    }

    private static let left = ["0001101", "0011001", "0010011", "0111101", "0100011", "0110001", "0101111", "0111011", "0110111", "0001011"]
    private static let right = left.map { String($0.map { $0 == "1" ? "0" : "1" }) }
    private static let even = right.map { String($0.reversed()) }
    private static let eanParity = ["LLLLLL", "LLGLGG", "LLGGLG", "LLGGGL", "LGLLGG", "LGGLLG", "LGGGLL", "LGLGLG", "LGLGGL", "LGGLGL"]
    private static let upceParity = ["GGGLLL", "GGLGLL", "GGLLGL", "GGLLLG", "GLGGLL", "GLLGGL", "GLLLGG", "GLGLGL", "GLGLLG", "GLLGLG"]

    private static func digits(_ payload: String) throws -> [Int] {
        try payload.utf8.map { byte in
            guard (48...57).contains(byte) else { throw RenderingError.unsupportedCharacters }
            return Int(byte - 48)
        }
    }

    private static func checkDigit(_ payload: [Int]) -> Int {
        let total = payload.reversed().enumerated().reduce(0) { sum, entry in
            sum + entry.element * (entry.offset.isMultiple(of: 2) ? 3 : 1)
        }
        return (10 - total % 10) % 10
    }

    private static func completeDigits(_ payload: String, dataLength: Int) throws -> [Int] {
        let values = try digits(payload)
        guard values.count == dataLength || values.count == dataLength + 1 else { throw RenderingError.wrongLength }
        let base = Array(values.prefix(dataLength))
        let digit = checkDigit(base)
        guard values.count == dataLength || values.last == digit else { throw RenderingError.checksum }
        return base + [digit]
    }

    private static func ean13(_ payload: String) throws -> String {
        let values = try completeDigits(payload, dataLength: 12)
        let prefix = zip(values[1...6], eanParity[values[0]]).map { digit, parity in
            parity == "L" ? left[digit] : even[digit]
        }.joined()
        return "101" + prefix + "01010" + values[7...].map { right[$0] }.joined() + "101"
    }

    private static func ean8(_ payload: String) throws -> String {
        let values = try completeDigits(payload, dataLength: 7)
        return "101" + values.prefix(4).map { left[$0] }.joined() + "01010" + values.suffix(4).map { right[$0] }.joined() + "101"
    }

    private static func upce(_ payload: String) throws -> String {
        let values = try digits(payload)
        guard (6...8).contains(values.count) else { throw RenderingError.wrongLength }
        let system = values.count == 6 ? 0 : values[0]
        guard system == 0 || system == 1 else { throw RenderingError.checksum }
        let body = Array(values.count == 6 ? values[...] : values[1...6])
        let expanded: [Int]
        switch body[5] {
        case 0...2: expanded = [system, body[0], body[1], body[5], 0, 0, 0, 0, body[2], body[3], body[4]]
        case 3: expanded = [system, body[0], body[1], body[2], 0, 0, 0, 0, 0, body[3], body[4]]
        case 4: expanded = [system, body[0], body[1], body[2], body[3], 0, 0, 0, 0, 0, body[4]]
        default: expanded = [system, body[0], body[1], body[2], body[3], body[4], 0, 0, 0, 0, body[5]]
        }
        let digit = checkDigit(expanded)
        guard values.count < 8 || values.last == digit else { throw RenderingError.checksum }
        let bars = zip(body, upceParity[digit]).map { digit, parity in
            (parity == "G") == (system == 0) ? even[digit] : left[digit]
        }.joined()
        return "101" + bars + "010101"
    }
}

/// ISO/IEC 16022 ECC 200 square symbols, with ASCII compaction and UTF-8 ECI.
private struct DataMatrix {
    private struct Symbol {
        let region: Int
        let regions: Int
        let dataWords: Int
        let blocks: Int
        let ecc: Int

        init(_ region: Int, _ regions: Int, _ dataWords: Int, _ blocks: Int, _ ecc: Int) {
            self.region = region
            self.regions = regions
            self.dataWords = dataWords
            self.blocks = blocks
            self.ecc = ecc
        }

        static let sizes: [Self] = [
            .init(8, 1, 3, 1, 5), .init(10, 1, 5, 1, 7), .init(12, 1, 8, 1, 10),
            .init(14, 1, 12, 1, 12), .init(16, 1, 18, 1, 14), .init(18, 1, 22, 1, 18),
            .init(20, 1, 30, 1, 20), .init(22, 1, 36, 1, 24), .init(24, 1, 44, 1, 28),
            .init(14, 2, 62, 1, 36), .init(16, 2, 86, 1, 42), .init(18, 2, 114, 1, 48),
            .init(20, 2, 144, 1, 56), .init(22, 2, 174, 1, 68), .init(24, 2, 204, 2, 42),
            .init(14, 4, 280, 2, 56), .init(16, 4, 368, 4, 36), .init(18, 4, 456, 4, 48),
            .init(20, 4, 576, 4, 56), .init(22, 4, 696, 4, 68), .init(24, 4, 816, 6, 56),
            .init(18, 6, 1050, 6, 68), .init(20, 6, 1304, 8, 62), .init(22, 6, 1558, 10, 62)
        ]
    }

    let size: Int
    let modules: [Bool]

    init(_ payload: String) throws {
        var codewords = Self.encode(Array(payload.utf8))
        guard let symbol = Symbol.sizes.first(where: { $0.dataWords >= codewords.count }) else {
            throw BarcodeRenderer.RenderingError.tooLong
        }
        if codewords.count < symbol.dataWords { codewords.append(129) }
        while codewords.count < symbol.dataWords {
            let pad = 130 + (149 * (codewords.count + 1)) % 253
            codewords.append(UInt8(pad > 254 ? pad - 254 : pad))
        }
        let parity = (0..<symbol.blocks).map { block in
            let data = stride(from: block, to: symbol.dataWords, by: symbol.blocks).map { codewords[$0] }
            return Self.parity(data, degree: symbol.ecc)
        }
        // The 144-module symbol interleaves its two shorter blocks first.
        let firstParityBlock = symbol.dataWords == 1558 ? 8 : 0
        for index in 0..<symbol.ecc {
            for block in 0..<symbol.blocks {
                codewords.append(parity[(block + firstParityBlock) % symbol.blocks][index])
            }
        }
        var placement = Placement(size: symbol.region * symbol.regions, codewords: codewords)
        placement.fill()
        let side = (symbol.region + 2) * symbol.regions
        var output = [Bool](repeating: false, count: side * side)
        for y in 0..<side {
            for x in 0..<side {
                let regionX = x % (symbol.region + 2)
                let regionY = y % (symbol.region + 2)
                let dark: Bool
                switch (regionX, regionY) {
                case (_, 0): dark = regionX.isMultiple(of: 2)
                case (0, _), (_, symbol.region + 1): dark = true
                case (symbol.region + 1, _): dark = !regionY.isMultiple(of: 2)
                default:
                    let dataX = (x / (symbol.region + 2)) * symbol.region + regionX - 1
                    let dataY = (y / (symbol.region + 2)) * symbol.region + regionY - 1
                    dark = placement.cells[dataY * placement.size + dataX] == true
                }
                output[y * side + x] = dark
            }
        }
        size = side
        modules = output
    }

    private static func encode(_ bytes: [UInt8]) -> [UInt8] {
        var codewords: [UInt8] = bytes.contains { $0 > 127 } ? [241, 27] : []
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            if (48...57).contains(byte), index + 1 < bytes.count, (48...57).contains(bytes[index + 1]) {
                codewords.append(130 + (byte - 48) * 10 + (bytes[index + 1] - 48))
                index += 2
            } else {
                if byte > 127 { codewords.append(235) }
                codewords.append((byte & 127) + 1)
                index += 1
            }
        }
        return codewords
    }

    private static func parity(_ data: [UInt8], degree: Int) -> [UInt8] {
        var polynomial: [UInt8] = [1]
        var root: UInt8 = 1
        for _ in 0..<degree {
            root = multiply(root, 2)
            var product = polynomial + [0]
            for index in polynomial.indices {
                product[index + 1] ^= multiply(polynomial[index], root)
            }
            polynomial = product
        }
        var remainder = data + [UInt8](repeating: 0, count: degree)
        for index in data.indices {
            let coefficient = remainder[index]
            for term in polynomial.indices {
                remainder[index + term] ^= multiply(polynomial[term], coefficient)
            }
        }
        return Array(remainder.suffix(degree))
    }

    private static func multiply(_ lhs: UInt8, _ rhs: UInt8) -> UInt8 {
        var multiplicand = UInt16(lhs)
        var multiplier = rhs
        var product: UInt16 = 0
        while multiplier > 0 {
            if multiplier & 1 != 0 { product ^= multiplicand }
            multiplier >>= 1
            multiplicand <<= 1
            if multiplicand & 0x100 != 0 { multiplicand ^= 0x12D }
        }
        return UInt8(product)
    }

    private struct Placement {
        let size: Int
        let codewords: [UInt8]
        var cells: [Bool?]
        var index = 0

        init(size: Int, codewords: [UInt8]) {
            self.size = size
            self.codewords = codewords
            cells = Array(repeating: nil, count: size * size)
        }

        mutating func fill() {
            var row = 4
            var column = 0
            repeat {
                if row == size && column == 0 {
                    place([(size-1, 0), (size-1, 1), (size-1, 2), (0, size-2), (0, size-1), (1, size-1), (2, size-1), (3, size-1)])
                }
                if row == size - 2 && column == 0 && size % 4 != 0 {
                    place([(size-3, 0), (size-2, 0), (size-1, 0), (0, size-4), (0, size-3), (0, size-2), (0, size-1), (1, size-1)])
                }
                if row == size - 2 && column == 0 && size % 8 == 4 {
                    place([(size-3, 0), (size-2, 0), (size-1, 0), (0, size-2), (0, size-1), (1, size-1), (2, size-1), (3, size-1)])
                }
                if row == size + 4 && column == 2 && size % 8 == 0 {
                    place([(size-1, 0), (size-1, size-1), (0, size-3), (0, size-2), (0, size-1), (1, size-3), (1, size-2), (1, size-1)])
                }
                repeat {
                    if row < size && column >= 0 && cells[row * size + column] == nil { utah(row, column) }
                    row -= 2
                    column += 2
                } while row >= 0 && column < size
                row += 1
                column += 3
                repeat {
                    if row >= 0 && column < size && cells[row * size + column] == nil { utah(row, column) }
                    row += 2
                    column -= 2
                } while row < size && column >= 0
                row += 3
                column += 1
            } while row < size || column < size
            if cells[size * size - 1] == nil {
                cells[size * size - 1] = true
                cells[(size - 2) * size + size - 2] = true
            }
        }

        mutating func utah(_ row: Int, _ column: Int) {
            place([(row-2, column-2), (row-2, column-1), (row-1, column-2), (row-1, column-1),
                   (row-1, column), (row, column-2), (row, column-1), (row, column)])
        }

        mutating func place(_ coordinates: [(Int, Int)]) {
            for (bit, coordinate) in coordinates.enumerated() {
                var (row, column) = coordinate
                if row < 0 {
                    row += size
                    column += 4 - (size + 4) % 8
                }
                if column < 0 {
                    column += size
                    row += 4 - (size + 4) % 8
                }
                cells[row * size + column] = codewords[index] & (1 << (7 - bit)) != 0
            }
            index += 1
        }
    }
}
