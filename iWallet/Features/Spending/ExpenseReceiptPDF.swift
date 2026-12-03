import UIKit

enum ExpenseReceiptPDF {
    static func make(date: Date, entries: [ExpenseSnapshot]) throws -> URL {
        let bounds = CGRect(x: 0, y: 0, width: 595, height: 842)
        let rows = entries.sorted { $0.occurredAt < $1.occurredAt }
        let totals = Dictionary(grouping: rows, by: \.currencyCode).mapValues { list in
            list.reduce(Decimal.zero) { $0 + $1.amount }
        }
        let renderer = UIGraphicsPDFRenderer(bounds: bounds)
        let data = renderer.pdfData { page in
            var pageNumber = 0
            var y: CGFloat = 0

            func beginPage() {
                page.beginPage()
                pageNumber += 1
                let ink = UIColor(red: 0.08, green: 0.15, blue: 0.17, alpha: 1)
                let accent = UIColor(red: 0.10, green: 0.37, blue: 0.32, alpha: 1)
                ink.setFill()
                UIBezierPath(roundedRect: CGRect(x: 39, y: 38, width: 517, height: 109), cornerRadius: 17).fill()
                draw("iWallet", x: 58, y: 52, width: 265, size: 20, color: .white, weight: .bold)
                draw(String(localized: "Daily spending receipt"), x: 58, y: 80, width: 469, size: 25, color: .white, weight: .semibold)
                draw(date.formatted(date: .complete, time: .omitted), x: 60, y: 115, width: 455, size: 11, color: UIColor(white: 0.84, alpha: 1))
                draw(String(localized: "Personal spending record"), x: 42, y: 798, width: 305, size: 10, color: .darkGray)
                draw(String(localized: "Page \(pageNumber)"), x: 406, y: 798, width: 147, size: 10, color: .darkGray, align: .right)
                draw(String(localized: "Transaction"), x: 47, y: 162, width: 286, size: 11, color: accent, weight: .bold)
                draw(String(localized: "Amount"), x: 366, y: 162, width: 181, size: 11, color: accent, weight: .bold, align: .right)
                rule(at: 182)
                y = 195
            }

            beginPage()
            if rows.isEmpty {
                draw(String(localized: "No expenses recorded."), x: 48, y: y, width: 498, size: 14, color: .darkGray)
                y += 35
            }
            for item in rows {
                if y > 732 { beginPage() }
                let detail = [item.occurredAt.formatted(date: .omitted, time: .shortened), item.category, item.paymentMethod]
                    .filter { !$0.isEmpty }.joined(separator: "  ·  ")
                draw(item.title, x: 48, y: y, width: 324, size: 14, color: .black, weight: .semibold)
                draw(money(item.amount, code: item.currencyCode), x: 378, y: y, width: 167, size: 13, color: .black, weight: .semibold, align: .right)
                draw(detail, x: 48, y: y + 20, width: 495, size: 10, color: .darkGray)
                rule(at: y + 37)
                y += 47
            }

            if !totals.isEmpty {
                if y > 680 { beginPage() }
                draw(String(localized: "Totals by currency"), x: 48, y: y + 8, width: 490, size: 16, color: .black, weight: .bold)
                y += 37
                for code in totals.keys.sorted() {
                    if y > 746 { beginPage() }
                    if let amount = totals[code] {
                        draw(code, x: 48, y: y, width: 210, size: 13, color: .darkGray)
                        draw(money(amount, code: code), x: 302, y: y, width: 244, size: 15, color: .black, weight: .bold, align: .right)
                    }
                    y += 25
                }
            }
        }

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("iWalletReceipts", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        removeExpiredFiles(from: directory)
        let url = directory.appendingPathComponent("iWallet-Receipt-\(UUID().uuidString.prefix(8)).pdf")
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }

    private static func draw(
        _ title: String,
        x: CGFloat,
        y: CGFloat,
        width: CGFloat,
        size: CGFloat,
        color: UIColor,
        weight: UIFont.Weight = .regular,
        align: NSTextAlignment = .left
    ) {
        let style = NSMutableParagraphStyle()
        style.alignment = align
        style.lineBreakMode = .byTruncatingTail
        let font = UIFont.systemFont(ofSize: size, weight: weight)
        (title as NSString).draw(in: CGRect(x: x, y: y, width: width, height: ceil(font.lineHeight) + 2), withAttributes: [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: style
        ])
    }

    private static func rule(at y: CGFloat) {
        UIColor(white: 0.89, alpha: 1).setStroke()
        let line = UIBezierPath()
        line.move(to: CGPoint(x: 47, y: y))
        line.addLine(to: CGPoint(x: 548, y: y))
        line.lineWidth = 0.6
        line.stroke()
    }

    private static func money(_ amount: Decimal, code: String) -> String {
        amount.formatted(.currency(code: code))
    }

    private static func removeExpiredFiles(from directory: URL) {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles
        )) ?? []
        let cutoff = Date.now.addingTimeInterval(-86_400)
        for file in files where file.pathExtension == "pdf" {
            guard let modified = try? file.resourceValues(forKeys: keys).contentModificationDate,
                  modified < cutoff else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }
}
