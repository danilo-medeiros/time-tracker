import CoreGraphics
import CoreText
import Foundation
import TimeTrackerCore

enum InvoicePDF {
    static func render(_ invoice: IssuedInvoice) throws -> Data {
        let data = NSMutableData()
        var page = CGRect(x: 0, y: 0, width: 595, height: 842)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &page, [
                kCGPDFContextTitle: "Invoice \(invoice.number)",
                kCGPDFContextAuthor: invoice.draft.issuer.name
              ] as CFDictionary) else { throw CocoaError(.fileWriteUnknown) }
        var renderer = Renderer(context: context, invoice: invoice, page: page)
        renderer.draw()
        context.closePDF()
        return data as Data
    }

    private struct Renderer {
        let context: CGContext
        let invoice: IssuedInvoice
        let page: CGRect

        private let left: CGFloat = 44
        private let right: CGFloat = 551
        private let bottom: CGFloat = 782
        private let timeColumn: CGFloat = 426
        private let taskWidth: CGFloat = 300
        private let ink = CGColor(red: 0.11, green: 0.16, blue: 0.22, alpha: 1)
        private let secondary = CGColor(red: 0.31, green: 0.37, blue: 0.44, alpha: 1)
        private let tint = CGColor(red: 0.92, green: 0.95, blue: 0.99, alpha: 1)
        private let rule = CGColor(red: 0.85, green: 0.88, blue: 0.91, alpha: 1)

        private var pageNumber = 0
        private var y: CGFloat = 0
        private var project: String?

        init(context: CGContext, invoice: IssuedInvoice, page: CGRect) {
            self.context = context
            self.invoice = invoice
            self.page = page
        }

        mutating func draw() {
            let draft = invoice.draft
            let currency = draft.client.currency
            beginPage()
            drawContacts(draft.issuer, draft.client.contact)
            y += 14
            ensureSpace(54, table: false)
            drawTableHeader()

            for section in draft.sections {
                project = nil
                ensureSpace(53, table: true)
                project = section.project
                drawProject(section.project)
                for line in section.linesByDescendingAmount {
                    let task = wrapped(line.task, width: taskWidth, size: 10.5)
                    if task.count > 1, task.count <= 40 {
                        ensureSpace(CGFloat(task.count) * 14 + 8, table: true)
                    }
                    for (index, wordLine) in task.enumerated() {
                        ensureSpace(16, table: true)
                        drawLine(wordLine, x: left, y: y, size: 10.5)
                        if index == 0 {
                            text(InvoiceFormatting.duration(line.seconds), trailing: timeColumn, y: y)
                            text(InvoiceFormatting.money(line.amount, currency: currency), trailing: right, y: y)
                        }
                        y += 14
                    }
                    y += 7
                }
                y += 9
            }

            project = nil
            ensureSpace(53, table: false)
            fill(tint, x: left, y: y, width: right - left, height: 38)
            text("Total", x: left + 10, y: y + 11, size: 12, bold: true)
            text(InvoiceFormatting.duration(draft.totalSeconds), trailing: 345,
                 y: y + 11, size: 12, bold: true)
            text(InvoiceFormatting.rate(draft.hourlyRate, currency: currency), trailing: 447,
                 y: y + 11, size: 12, bold: true)
            text(InvoiceFormatting.money(draft.totalAmount, currency: currency), trailing: right - 10,
                 y: y + 10, size: 14, bold: true)
            finishPage()
        }

        private mutating func beginPage() {
            context.beginPDFPage(nil)
            pageNumber += 1
            if pageNumber == 1 {
                text("Invoice", x: left, y: 44, size: 34, bold: true)
                text(invoice.number, trailing: right, y: 51, size: 16, bold: true)
                text(InvoiceFormatting.month(invoice.draft.month), trailing: right, y: 75, size: 11,
                     color: secondary)
                fill(rule, x: left, y: 103, width: right - left, height: 1)
                y = 124
            } else {
                text("Invoice \(invoice.number)", x: left, y: 42, size: 15, bold: true)
                text(InvoiceFormatting.month(invoice.draft.month), trailing: right, y: 45, size: 10,
                     color: secondary)
                y = 75
            }
        }

        private func finishPage() {
            fill(rule, x: left, y: 801, width: right - left, height: 1)
            text(invoice.number, x: left, y: 810, size: 9, color: secondary)
            text("Page \(pageNumber)", trailing: right, y: 810, size: 9, color: secondary)
            context.endPDFPage()
        }

        private mutating func ensureSpace(_ height: CGFloat, table: Bool) {
            guard y + height > bottom else { return }
            finishPage()
            beginPage()
            if table {
                drawTableHeader()
                if let project, let line = wrapped(project, width: right - left, size: 12, bold: true).first {
                    drawLine(line, x: left, y: y, size: 12)
                    y += 21
                }
            }
        }

        private mutating func drawContacts(_ issuer: BillingContact, _ client: BillingContact) {
            let width = (right - left - 26) / 2
            let secondX = left + width + 26
            text("From", x: left, y: y, size: 9, bold: true, color: secondary)
            text("Bill to", x: secondX, y: y, size: 9, bold: true, color: secondary)
            y += 17
            let issuerLines = contactLines(issuer, width: width)
            let clientLines = contactLines(client, width: width)
            for index in 0..<max(issuerLines.count, clientLines.count) {
                ensureSpace(17, table: false)
                if issuerLines.indices.contains(index) {
                    drawLine(issuerLines[index], x: left, y: y, size: 12)
                }
                if clientLines.indices.contains(index) {
                    drawLine(clientLines[index], x: secondX, y: y, size: 12)
                }
                y += 15
            }
        }

        private func contactLines(_ contact: BillingContact, width: CGFloat) -> [CTLine] {
            let name = wrapped(contact.name, width: width, size: 12, bold: true)
            return contact.details.isEmpty ? name : name + wrapped(contact.details, width: width, size: 10.5)
        }

        private mutating func drawTableHeader() {
            text("Task", x: left, y: y, size: 10, bold: true, color: secondary)
            text("Time", trailing: timeColumn, y: y, size: 10, bold: true, color: secondary)
            text("Amount", trailing: right, y: y, size: 10, bold: true, color: secondary)
            y += 17
            fill(rule, x: left, y: y, width: right - left, height: 1)
            y += 10
        }

        private mutating func drawProject(_ name: String) {
            for line in wrapped(name, width: right - left, size: 12, bold: true) {
                ensureSpace(16, table: true)
                drawLine(line, x: left, y: y, size: 12)
                y += 16
            }
            y += 5
        }

        private func fill(_ color: CGColor, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
            context.setFillColor(color)
            context.fill(CGRect(x: x, y: page.height - y - height, width: width, height: height))
        }

        private func text(_ value: String, x: CGFloat? = nil, trailing: CGFloat? = nil,
                          y: CGFloat, size: CGFloat = 10.5, bold: Bool = false, color: CGColor? = nil) {
            let line = CTLineCreateWithAttributedString(attributed(value, size: size, bold: bold, color: color))
            let origin = x ?? ((trailing ?? right) - CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)))
            drawLine(line, x: origin, y: y, size: size)
        }

        private func drawLine(_ line: CTLine, x: CGFloat, y: CGFloat, size: CGFloat) {
            context.textMatrix = .identity
            context.textPosition = CGPoint(x: x, y: page.height - y - size)
            CTLineDraw(line, context)
        }

        private func wrapped(_ value: String, width: CGFloat, size: CGFloat, bold: Bool = false) -> [CTLine] {
            value.components(separatedBy: .newlines).flatMap { paragraph -> [CTLine] in
                let text = attributed(paragraph, size: size, bold: bold)
                guard text.length > 0 else { return [CTLineCreateWithAttributedString(text)] }
                let typesetter = CTTypesetterCreateWithAttributedString(text)
                var lines: [CTLine] = []
                var start = 0
                while start < text.length {
                    let count = max(1, CTTypesetterSuggestLineBreak(typesetter, start, width))
                    lines.append(CTTypesetterCreateLine(typesetter, CFRange(location: start, length: count)))
                    start += count
                }
                return lines
            }
        }

        private func attributed(_ text: String, size: CGFloat, bold: Bool, color: CGColor? = nil) -> NSAttributedString {
            let font = CTFontCreateWithName((bold ? "HelveticaNeue-Bold" : "HelveticaNeue") as CFString, size, nil)
            return NSAttributedString(string: text, attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color ?? ink
            ])
        }
    }
}
