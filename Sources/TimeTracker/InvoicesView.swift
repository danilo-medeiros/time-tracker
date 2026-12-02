import SwiftUI
import TimeTrackerCore
import UniformTypeIdentifiers

struct InvoicesView: View {
    @ObservedObject var model: TrackerModel

    @State private var date = InvoiceFormatting.billingCalendar.date(byAdding: .month, value: -1, to: Date()) ?? Date()
    @State private var clientID: UUID?
    @State private var form: BillingForm?
    @State private var draftToIssue: InvoiceDraft?
    @State private var showIssueConfirmation = false
    @State private var export: InvoicePDFDocument?
    @State private var exportName = ""
    @State private var showExport = false
    @State private var exportError: String?

    private enum BillingForm: Identifiable {
        case client(BillingClient?)
        case issuer(BillingContact)

        var id: String {
            switch self {
            case .client(let client): return client?.id.uuidString ?? "new-client"
            case .issuer: return "issuer"
            }
        }
    }

    private var calendar: Calendar { InvoiceFormatting.billingCalendar }
    private var month: BillingMonth { BillingMonth(containing: date, calendar: calendar) }
    private var clients: [BillingClient] {
        model.billing.clients.sorted { $0.contact.name.localizedStandardCompare($1.contact.name) == .orderedAscending }
    }
    private var client: BillingClient? { clients.first { $0.id == clientID } }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    clientPicker
                    Spacer()
                    billingActions
                }
                VStack(alignment: .leading, spacing: 10) {
                    clientPicker
                    billingActions
                }
            }

            if let client {
                monthNavigation
                if let issued = model.billing.invoice(clientID: client.id, month: month) {
                    invoicePreview(issued.draft, issued: issued)
                } else if let draft = model.invoiceDraft(clientID: client.id, month: month, calendar: calendar) {
                    if draft.sections.isEmpty {
                        Text("No completed billable entries for this client and month.")
                            .foregroundStyle(.secondary)
                    } else {
                        invoicePreview(draft, issued: nil)
                    }
                } else {
                    Text("Hourly invoices are turned off for this client.").foregroundStyle(.secondary)
                }
            } else if clients.isEmpty {
                Text("Add a client, then assign their projects in Projects.")
                    .foregroundStyle(.secondary)
            }
        }
        .onAppear {
            if clientID == nil { clientID = clients.first(where: { $0.hourlyRate != nil })?.id ?? clients.first?.id }
        }
        .sheet(item: $form) { item in
            switch item {
            case .client(let client):
                BillingDetailsForm(client: client) { contact, rate, currency in
                    let updated = BillingClient(id: client?.id ?? UUID(), contact: contact,
                                                hourlyRate: rate, currency: currency)
                    guard model.saveClient(updated, replacing: client) else { return model.error }
                    clientID = updated.id
                    return nil
                }
            case .issuer(let issuer):
                BillingDetailsForm(issuer: issuer) { contact, _, _ in
                    model.saveIssuer(contact, replacing: issuer) ? nil : model.error
                }
            }
        }
        .alert("Issue this invoice?", isPresented: $showIssueConfirmation, presenting: draftToIssue) { draft in
            Button("Issue Invoice") { _ = model.issueInvoice(draft, calendar: calendar) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Save the invoice number, client details, hours, and charges as a permanent record.")
        }
        .fileExporter(isPresented: $showExport, document: export, contentType: .pdf,
                      defaultFilename: exportName) { result in
            if case .failure(let error) = result { exportError = error.localizedDescription }
        }
        .alert("Couldn’t export the invoice", isPresented: Binding(
            get: { exportError != nil }, set: { if !$0 { exportError = nil } }
        )) {
            Button("OK") { exportError = nil }
        } message: {
            Text(exportError ?? "")
        }
    }

    private var clientPicker: some View {
        HStack {
            Picker("Client", selection: $clientID) {
                Text("Select a client").tag(nil as UUID?)
                ForEach(clients) { client in
                    Text(client.contact.name).tag(Optional(client.id))
                }
            }
            .disabled(clients.isEmpty)
            .frame(maxWidth: 250, alignment: .leading)
            if let client {
                Button("Edit Client…") { form = .client(client) }
            }
        }
    }

    private var billingActions: some View {
        HStack {
            Button("Business Details…") { form = .issuer(model.billing.issuer) }
            Button("Add Client…") { form = .client(nil) }
        }
        .fixedSize()
    }

    private var monthNavigation: some View {
        HStack(spacing: 10) {
            Text(InvoiceFormatting.month(month))
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            monthButton(-1, title: "Previous month", icon: "chevron.left")
            monthButton(1, title: "Next month", icon: "chevron.right")
        }
    }

    private func monthButton(_ offset: Int, title: String, icon: String) -> some View {
        Button {
            if let start = month.interval(in: calendar)?.start,
               let next = calendar.date(byAdding: .month, value: offset, to: start) { date = next }
        } label: { Image(systemName: icon) }
            .accessibilityLabel(title)
            .help(title)
    }

    private func invoicePreview(_ draft: InvoiceDraft, issued: IssuedInvoice?) -> some View {
        let currency = draft.client.currency
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(issued?.number ?? "Draft").font(.headline)
                Spacer()
                if let issued {
                    Button("Export PDF…") { exportPDF(issued) }
                        .buttonStyle(.borderedProminent)
                } else {
                    if draft.issuer.name.isEmpty {
                        Text("Add your business details to issue this invoice.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button("Issue Invoice…") {
                        draftToIssue = draft
                        showIssueConfirmation = true
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(draft.issuer.name.isEmpty)
                }
            }

            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 9) {
                GridRow {
                    Text("Task").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Time").gridColumnAlignment(.trailing)
                    Text("Amount").gridColumnAlignment(.trailing)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

                ForEach(draft.sections) { section in
                    Divider().gridCellColumns(3)
                    Text(section.project)
                        .font(.headline)
                        .gridCellColumns(3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(section.linesByDescendingAmount) { line in
                        GridRow(alignment: .top) {
                            Text(line.task).fixedSize(horizontal: false, vertical: true)
                            Text(InvoiceFormatting.duration(line.seconds))
                            Text(InvoiceFormatting.money(line.amount, currency: currency))
                        }
                        .monospacedDigit()
                    }
                }
            }
            Divider()
            HStack(spacing: 16) {
                Text("Total")
                Spacer()
                Text(InvoiceFormatting.duration(draft.totalSeconds))
                Text(InvoiceFormatting.rate(draft.hourlyRate, currency: currency))
                Text(InvoiceFormatting.money(draft.totalAmount, currency: currency))
            }
            .fontWeight(.semibold)
            .monospacedDigit()
        }
        .padding(18)
        .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
    }

    private func exportPDF(_ invoice: IssuedInvoice) {
        do {
            export = InvoicePDFDocument(data: try InvoicePDF.render(invoice))
            exportName = invoice.number
            showExport = true
        } catch {
            exportError = error.localizedDescription
        }
    }
}

private struct BillingDetailsForm: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var details: String
    @State private var hourly: Bool
    @State private var rate: String
    @State private var currency: String
    @State private var error: String?

    let title: String
    let isClient: Bool
    let save: (BillingContact, Decimal?, String) -> String?

    init(client: BillingClient?, save: @escaping (BillingContact, Decimal?, String) -> String?) {
        title = client == nil ? "New client" : "Edit client"
        isClient = true
        self.save = save
        _name = State(initialValue: client?.contact.name ?? "")
        _details = State(initialValue: client?.contact.details ?? "")
        _hourly = State(initialValue: client == nil || client?.hourlyRate != nil)
        _rate = State(initialValue: client?.hourlyRate.map(InvoiceFormatting.rateInput) ?? "")
        _currency = State(initialValue: client?.currency ?? "EUR")
    }

    init(issuer: BillingContact, save: @escaping (BillingContact, Decimal?, String) -> String?) {
        title = "Business details"
        isClient = false
        self.save = save
        _name = State(initialValue: issuer.name)
        _details = State(initialValue: issuer.details)
        _hourly = State(initialValue: false)
        _rate = State(initialValue: "")
        _currency = State(initialValue: "EUR")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.title2.weight(.semibold))
            Form {
                TextField(isClient ? "Client name" : "Business name", text: $name)
                TextField("Billing details", text: $details, axis: .vertical)
                    .lineLimit(3...7)
                if isClient {
                    Toggle("Generate hourly invoices", isOn: $hourly)
                    if hourly {
                        TextField("Hourly rate", text: $rate)
                        TextField("Currency code", text: $currency, prompt: Text("EUR"))
                    }
                }
            }
            if let error {
                Text(error).font(.callout).foregroundStyle(.orange)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save", action: saveDetails)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 430)
    }

    private func saveDetails() {
        let contact = BillingContact(name: name, details: details)
        let hourlyRate = hourly ? InvoiceFormatting.parseRate(rate) : nil
        let code = currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !contact.name.isEmpty,
              !hourly || (hourlyRate != nil && Locale.commonISOCurrencyCodes.contains(code)) else {
            error = BillingError.invalidDetails.localizedDescription
            return
        }
        let savedCurrency = Locale.commonISOCurrencyCodes.contains(code) ? code : "EUR"
        if let message = save(contact, hourlyRate, savedCurrency) {
            error = message
        } else {
            dismiss()
        }
    }
}

private struct InvoicePDFDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.pdf]
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let contents = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        data = contents
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
