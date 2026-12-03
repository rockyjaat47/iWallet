import SwiftData
import SwiftUI

struct ExpenseOptions {
    let categories: [String]
    let methods: [String]
    let books: [String]

    init(_ expenses: [ExpenseEntry]) {
        categories = Self.choices([
            String(localized: "Uncategorized"), String(localized: "Dining"), String(localized: "Groceries"),
            String(localized: "Transport"), String(localized: "Shopping"), String(localized: "Bills"),
            String(localized: "Health"), String(localized: "Entertainment"), String(localized: "Travel")
        ] + expenses.map(\.category))
        methods = Self.choices([
            String(localized: "Unspecified"), String(localized: "Cash"), String(localized: "Credit Card"),
            String(localized: "Debit Card"), "UPI", String(localized: "Bank Transfer"), String(localized: "Digital Wallet")
        ] + expenses.map(\.paymentMethod))
        books = Self.books(in: expenses)
    }

    static func books(in expenses: [ExpenseEntry]) -> [String] {
        choices([
            String(localized: "General"), String(localized: "Personal"), String(localized: "Household"),
            String(localized: "Work"), String(localized: "Travel")
        ] + expenses.map(\.book))
    }

    static func choices(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { value in
            !value.isEmpty && seen.insert(value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)).inserted
        }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    static func matches(_ first: String, _ second: String) -> Bool {
        first.compare(second, options: [.caseInsensitive, .diacriticInsensitive], locale: .current) == .orderedSame
    }
}

@MainActor
struct ExpenseEditorView: View {
    let entry: ExpenseEntry?
    let options: ExpenseOptions
    var onCancel: (() -> Void)?
    let onSave: (ExpenseEntry) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.locale) private var locale
    @State private var draft: ExpenseDraft
    @State private var amount: String
    @State private var errorMessage: String?
    @State private var confirmingDelete = false

    init(entry: ExpenseEntry? = nil, draft: ExpenseDraft, options: ExpenseOptions,
         onCancel: (() -> Void)? = nil, onSave: @escaping (ExpenseEntry) -> Void) {
        self.entry = entry
        self.options = options
        self.onCancel = onCancel
        self.onSave = onSave
        _draft = State(initialValue: draft)
        _amount = State(initialValue: draft.amount == 0 ? "" : WalletMoneyFields.display(draft.amount))
    }

    var body: some View {
        Form {
            if reviewingAlert {
                Section {
                    Label("Review the amount, merchant, and date before saving.", systemImage: "checklist")
                        .foregroundStyle(.secondary)
                }
            }

            Section("Amount") {
                TextField("0.00", text: $amount)
                    .keyboardType(.decimalPad)
                    .font(.largeTitle.monospacedDigit())
                    .accessibilityLabel("Amount")
                    .accessibilityIdentifier("spending.editor.amount")
                Picker("Currency", selection: $draft.currencyCode) {
                    ForEach(currencyCodes, id: \.self) { code in
                        Text(code).tag(code)
                    }
                }
                .pickerStyle(.navigationLink)
            }

            Section("Expense Details") {
                TextField("Merchant or Title", text: $draft.title)
                    .textInputAutocapitalization(.words)
                    .accessibilityIdentifier("spending.editor.title")
                DatePicker("Date and Time", selection: $draft.occurredAt)
                choiceLink("Category", selection: $draft.category, values: options.categories)
                choiceLink("Payment Method", selection: $draft.paymentMethod, values: options.methods)
                choiceLink("Book", selection: $draft.book, values: options.books)
            }

            Section("Note") {
                TextField("Optional Note", text: $draft.note, axis: .vertical)
                    .lineLimit(2...5)
            }

            if entry != nil {
                Section {
                    Button("Delete Expense", systemImage: "trash", role: .destructive) {
                        confirmingDelete = true
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background { WalletBackdrop() }
        .navigationTitle(entry != nil ? Text("Edit Expense") : reviewingAlert ? Text("Review Transaction") : Text("Add Expense"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(reviewingAlert ? "Back" : "Cancel") {
                    if let onCancel { onCancel() } else { dismiss() }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save)
                    .disabled(parsedAmount == nil || draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("spending.editor.save")
            }
        }
        .confirmationDialog("Delete This Expense?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete Expense", role: .destructive, action: delete)
        }
        .alert("Spending", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var currencyCodes: [String] {
        Set(Locale.commonISOCurrencyCodes + [draft.currencyCode]).sorted()
    }

    private var reviewingAlert: Bool {
        entry == nil && draft.source == .alert
    }

    private var parsedAmount: Decimal? {
        guard let parsed = WalletMoneyFields.parse(amount, locale: locale), parsed > 0 else { return nil }
        return parsed
    }

    private func choiceLink(_ title: LocalizedStringKey, selection: Binding<String>, values: [String]) -> some View {
        NavigationLink {
            ExpenseChoiceView(title: title, selection: selection, values: values)
        } label: {
            LabeledContent(title, value: selection.wrappedValue)
        }
    }

    private func save() {
        guard let parsedAmount else { return }
        draft.amount = parsedAmount
        do {
            if reviewingAlert {
                switch try ExpenseStore.importReviewedAlert(draft, in: context) {
                case .inserted(let saved): onSave(saved)
                case .duplicate:
                    errorMessage = String(localized: "This transaction was already recorded.")
                }
            } else {
                onSave(try ExpenseStore.upsert(draft, editing: entry, in: context))
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func delete() {
        guard let entry else { return }
        do {
            try ExpenseStore.delete(entry, in: context)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct ExpenseChoiceView: View {
    let title: LocalizedStringKey
    @Binding var selection: String
    let values: [String]

    @Environment(\.dismiss) private var dismiss
    @State private var customValue = ""
    @State private var search = ""

    var body: some View {
        List {
            Section("Custom") {
                TextField("Enter a Name", text: $customValue)
                    .textInputAutocapitalization(.words)
                    .onSubmit(saveCustomChoice)
                Button("Use Custom Name", action: saveCustomChoice).disabled(trimmedCustomValue.isEmpty)
            }
            Section("Choose an Option") {
                ForEach(options, id: \.self) { value in
                    Button {
                        choose(value)
                    } label: {
                        HStack {
                            Text(value).foregroundStyle(.primary)
                            Spacer()
                            if value == selection {
                                Image(systemName: "checkmark")
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                    .accessibilityAddTraits(value == selection ? .isSelected : [])
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background { WalletBackdrop() }
        .navigationTitle(title)
        .searchable(text: $search, prompt: "Find an Option")
    }

    private var options: [String] {
        ExpenseOptions.choices([selection] + values).filter { search.isEmpty || $0.localizedStandardContains(search) }
    }

    private var trimmedCustomValue: String {
        customValue.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private func saveCustomChoice() {
        guard !trimmedCustomValue.isEmpty else { return }
        let existing = values.first { ExpenseOptions.matches($0, trimmedCustomValue) }
        choose(existing ?? trimmedCustomValue)
    }

    private func choose(_ value: String) {
        selection = value
        dismiss()
    }
}

@MainActor
struct ExpenseAlertImportView: View {
    let options: ExpenseOptions
    let onSave: (ExpenseEntry) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var alertText: String
    @State private var reviewedDraft: ExpenseDraft?
    @State private var errorMessage: String?

    init(text: String, options: ExpenseOptions, onSave: @escaping (ExpenseEntry) -> Void) {
        self.options = options
        self.onSave = onSave
        _alertText = State(initialValue: text)
    }

    var body: some View {
        NavigationStack {
            if let reviewedDraft {
                ExpenseEditorView(draft: reviewedDraft, options: options,
                                  onCancel: { self.reviewedDraft = nil }, onSave: onSave)
            } else {
                Form {
                    Section {
                        TextEditor(text: $alertText)
                            .frame(minHeight: 140)
                            .accessibilityLabel("Transaction Alert Text")
                            .accessibilityIdentifier("spending.alert.text")
                        PasteButton(payloadType: String.self) { values in
                            if let text = values.first { alertText = text }
                        }
                    } header: {
                        Text("Transaction Alert")
                    } footer: {
                        Text("Paste the text of a debit or purchase alert that you want to record. You can check the details before saving.")
                    }
                    if let errorMessage {
                        Section {
                            Text(errorMessage).foregroundStyle(.red)
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .background { WalletBackdrop() }
                .navigationTitle("Import Transaction Alert")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Review", action: review)
                            .disabled(alertText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
    }

    private func review() {
        do {
            reviewedDraft = try ExpenseAlertParser.parse(alertText)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
