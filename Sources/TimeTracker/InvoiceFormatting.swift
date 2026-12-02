import Foundation
import TimeTrackerCore

enum InvoiceFormatting {
    private static let decimalLocale = Locale(identifier: "pt_PT")

    static var billingCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    static func month(_ month: BillingMonth, calendar: Calendar = billingCalendar) -> String {
        guard let interval = month.interval(in: calendar) else { return "" }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("MMMM yyyy")
        return formatter.string(from: interval.start)
    }

    static func duration(_ seconds: TimeInterval) -> String {
        EntryHistoryView.duration(Int(seconds)).replacingOccurrences(of: " ", with: "")
    }

    static func money(_ amount: Decimal, currency: String) -> String {
        let formatter = NumberFormatter()
        formatter.locale = decimalLocale
        formatter.numberStyle = .currency
        formatter.currencyCode = currency
        return formatter.string(from: NSDecimalNumber(decimal: amount)) ?? ""
    }

    static func rate(_ rate: Decimal, currency: String) -> String {
        rateInput(rate) + " " + currency + "/h"
    }

    static func rateInput(_ rate: Decimal) -> String {
        NSDecimalNumber(decimal: rate).stringValue.replacingOccurrences(of: ".", with: ",")
    }

    static func parseRate(_ value: String) -> Decimal? {
        let input = value.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard input.range(of: #"^[0-9]+(?:\.[0-9]+)?$"#, options: .regularExpression) != nil,
              let rate = Decimal(string: input, locale: Locale(identifier: "en_US_POSIX")),
              !rate.isNaN, rate > 0 else { return nil }
        return rate
    }
}
