import SwiftData
import SwiftUI

@MainActor
struct PreAuthorisedPaymentsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \RecurringPayment.nextDate) private var payments: [RecurringPayment]
    @Query(sort: \WalletCard.sortOrder) private var cards: [WalletCard]
    @State private var editor: PaymentEditorRoute?
    @State private var saveError = false

    var body: some View {
        NavigationStack {
            Group {
                if payments.isEmpty {
                    ScrollView {
                        VStack(spacing: 20) {
                            WalletMenuEmpty(icon: "calendar.badge.clock", title: "No Recurring Payments",
                                            message: "Keep track of payment dates and get a reminder before each one is due.")
                            Button("Add Payment") { editor = PaymentEditorRoute(payment: nil) }
                                .buttonStyle(WalletGlassButtonStyle())
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                        .containerRelativeFrame(.vertical)
                    }
                } else {
                    List(sortedPayments) { payment in
                        Button {
                            editor = PaymentEditorRoute(payment: payment)
                        } label: {
                            paymentRow(payment)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                        .swipeActions {
                            Button(role: .destructive) { delete(payment) } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                        .contextMenu {
                            Button {
                                editor = PaymentEditorRoute(payment: payment)
                            } label: {
                                Label("Edit Payment", systemImage: "pencil")
                            }
                            Button(role: .destructive) { delete(payment) } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .modifier(WalletMenuCanvas())
            .navigationTitle("Pre-Authorised Payments")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { WalletMenuClose { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    WalletMenuToolbarButton(icon: "plus", label: "Add Payment") {
                        editor = PaymentEditorRoute(payment: nil)
                    }
                    .accessibilityIdentifier("addPayment")
                }
            }
            .sheet(item: $editor) { route in
                PaymentEditorView(payment: route.payment, cards: cards)
            }
            .alert("Couldn’t Update Payment", isPresented: $saveError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(WalletMenuError().localizedDescription)
            }
        }
    }

    private var sortedPayments: [RecurringPayment] {
        let now = Date.now
        return payments.sorted {
            (ReminderService.nextDueDate(for: $0, now: now) ?? $0.nextDate)
                < (ReminderService.nextDueDate(for: $1, now: now) ?? $1.nextDate)
        }
    }

    private func paymentRow(_ payment: RecurringPayment) -> some View {
        let nextDate = ReminderService.nextDueDate(for: payment) ?? payment.nextDate
        let card = cards.first { $0.id == payment.linkedCardID }

        return VStack(alignment: .leading, spacing: 7) {
            WalletMenuValues {
                Text(payment.merchant).font(.headline)
            } trailing: {
                Text(payment.amount, format: .currency(code: payment.currencyCode))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
            }
            WalletMenuValues {
                Text(nextDate, format: .dateTime.month(.abbreviated).day().year())
            } trailing: {
                Text(payment.cadence.label)
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            if let card {
                Label(card.title, systemImage: "creditcard")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .modifier(WalletMenuRecordSurface())
        .accessibilityElement(children: .combine)
    }

    private func delete(_ payment: RecurringPayment) {
        context.delete(payment)
        do {
            try context.save()
        } catch {
            context.rollback()
            saveError = true
        }
    }
}

private struct PaymentEditorRoute: Identifiable {
    let id = UUID()
    let payment: RecurringPayment?
}

@MainActor
private struct PaymentEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.modelContext) private var context
    @AppStorage(ReminderPreferences.payments) private var paymentAlerts = true
    let payment: RecurringPayment?
    let cards: [WalletCard]
    private let initialVisibleDate: Date
    @State private var merchant: String
    @State private var amount: String
    @State private var currencyCode: String
    @State private var nextDate: Date
    @State private var cadence: PaymentCadence
    @State private var linkedCardID: UUID?
    @State private var saveError = false

    init(payment: RecurringPayment?, cards: [WalletCard]) {
        self.payment = payment
        self.cards = cards
        initialVisibleDate = payment.flatMap { ReminderService.nextDueDate(for: $0) } ?? .now
        _merchant = State(initialValue: payment?.merchant ?? "")
        _amount = State(initialValue: payment.map { WalletMoneyFields.display($0.amount) } ?? "")
        _currencyCode = State(initialValue: payment?.currencyCode ?? Locale.current.currency?.identifier ?? "USD")
        _nextDate = State(initialValue: initialVisibleDate)
        _cadence = State(initialValue: payment?.cadence ?? .monthly)
        _linkedCardID = State(initialValue: cards.first { $0.id == payment?.linkedCardID }?.id)
    }

    private var merchantName: String { merchant.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var validAmount: Decimal? { WalletMoneyFields.parse(amount, locale: locale).flatMap { $0 > 0 ? $0 : nil } }

    var body: some View {
        NavigationStack {
            Form {
                Section("Payment Details") {
                    TextField("Merchant", text: $merchant)
                        .textContentType(.organizationName)
                        .accessibilityIdentifier("paymentMerchant")
                    WalletMoneyFields(amount: $amount, currencyCode: $currencyCode)
                }
                Section {
                    DatePicker("Next Date", selection: $nextDate,
                               in: Calendar.current.startOfDay(for: .now)..., displayedComponents: .date)
                    Picker("Repeats", selection: $cadence) {
                        ForEach(PaymentCadence.allCases, id: \.self) { cadence in
                            Text(cadence.label).tag(cadence)
                        }
                    }
                    Picker("Linked Card", selection: $linkedCardID) {
                        Text("None").tag(nil as UUID?)
                        ForEach(cards) { card in
                            Text(card.title).tag(Optional(card.id))
                        }
                    }
                } header: {
                    Text("Schedule")
                } footer: {
                    if paymentAlerts {
                        Text("Reminders are scheduled for the day before a payment is due.")
                    } else {
                        Text("You can turn on payment reminders in Notifications.")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .modifier(WalletMenuCanvas())
            .navigationTitle(payment == nil ? "Add Payment" : "Edit Payment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(merchantName.isEmpty || validAmount == nil)
                        .accessibilityIdentifier("savePayment")
                }
            }
            .alert("Couldn’t Save Payment", isPresented: $saveError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(WalletMenuError().localizedDescription)
            }
        }
    }

    private func save() {
        guard !merchantName.isEmpty, let validAmount else { return }
        let record = payment ?? RecurringPayment()
        record.merchant = merchantName
        record.amount = validAmount
        record.currencyCode = currencyCode
        if payment == nil || record.cadence != cadence || !Calendar.current.isDate(nextDate, inSameDayAs: initialVisibleDate) {
            record.nextDate = nextDate
        }
        record.cadence = cadence
        record.linkedCardID = linkedCardID
        if payment == nil { context.insert(record) }
        do {
            try context.save()
            if paymentAlerts {
                Task { await ReminderService.shared.requestAuthorizationIfNeeded() }
            }
            dismiss()
        } catch {
            context.rollback()
            saveError = true
        }
    }
}
