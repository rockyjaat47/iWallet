import SwiftUI

struct ExpenseTotal: Identifiable {
    let currency: String
    let amount: Decimal

    var id: String { currency }

    static func amounts(for entries: [ExpenseEntry]) -> [Self] {
        amounts(for: entries.map(\.snapshot))
    }

    static func amounts(for snapshots: [ExpenseSnapshot]) -> [Self] {
        let totals = ExpenseLedger.totals(for: snapshots)
        return totals.map { Self(currency: $0.key, amount: $0.value) }.sorted {
            if ($0.currency == "INR") != ($1.currency == "INR") { return $0.currency == "INR" }
            return $0.currency < $1.currency
        }
    }
}

struct ExpenseRow: View {
    let entry: ExpenseEntry

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            WalletMenuSymbol(icon: entry.source == .alert ? "text.bubble" : "creditcard",
                             tint: Color(red: 0.28, green: 0.66, blue: 0.58))
            VStack(alignment: .leading, spacing: 6) {
                WalletMenuValues {
                    Text(entry.title).font(.headline)
                } trailing: {
                    Text(entry.amount, format: .currency(code: entry.currencyCode))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                }
                HStack(spacing: 6) {
                    Text(entry.category)
                    Text("·").accessibilityHidden(true)
                    Text(entry.occurredAt, format: .dateTime.hour().minute())
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(.primary)
        .modifier(WalletMenuRecordSurface())
        .accessibilityElement(children: .combine)
    }
}

struct ExpenseDateJumpView: View {
    let onSelect: (Date) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Date

    init(day: Date, onSelect: @escaping (Date) -> Void) {
        _selected = State(initialValue: day)
        self.onSelect = onSelect
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                DatePicker("Expense Date", selection: $selected, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .frame(maxWidth: 440)
                    .padding(16)
                    .frame(maxWidth: .infinity)
            }
            .background { WalletBackdrop() }
            .navigationTitle("Choose a Date")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Go") { onSelect(selected) } }
            }
        }
    }
}

struct SpendingHistoryView: View {
    let entries: [ExpenseEntry]
    let onSelect: (Date) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var jumpDate: Date
    @State private var visibleDays = 45

    init(entries: [ExpenseEntry], day: Date, onSelect: @escaping (Date) -> Void) {
        self.entries = entries
        self.onSelect = onSelect
        _jumpDate = State(initialValue: day)
    }

    var body: some View {
        NavigationStack {
            List {
                DatePicker("Jump to Date", selection: $jumpDate, displayedComponents: .date)
                    .onChange(of: jumpDate) { _, date in onSelect(date) }
                if entries.isEmpty {
                    ContentUnavailableView("No Expense History", systemImage: "clock",
                                           description: Text("Recorded expenses appear here by day."))
                        .listRowBackground(Color.clear)
                } else {
                    let groups = Dictionary(grouping: entries) { Calendar.current.startOfDay(for: $0.occurredAt) }
                    let days = groups.keys.sorted(by: >)
                    Section("Recorded Days") {
                        ForEach(days.prefix(visibleDays), id: \.self) { day in
                            let dayEntries = groups[day] ?? []
                            Button {
                                onSelect(day)
                            } label: {
                                WalletMenuValues {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(day, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day().year())
                                            .font(.headline)
                                        Text(dayEntries.count == 1 ? "1 expense" : "\(dayEntries.count) expenses")
                                            .font(.footnote)
                                            .foregroundStyle(.secondary)
                                    }
                                } trailing: {
                                    VStack(alignment: .trailing, spacing: 4) {
                                        ForEach(ExpenseTotal.amounts(for: dayEntries)) { total in
                                            Text(total.amount, format: .currency(code: total.currency))
                                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                        }
                                    }
                                }
                                .foregroundStyle(.primary)
                            }
                        }
                        if days.count > visibleDays {
                            Button("Show More") { visibleDays += 45 }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background { WalletBackdrop() }
            .navigationTitle("Expense History")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { WalletMenuClose { dismiss() } }
            }
        }
    }
}

struct SpendingInsightsView: View {
    let entries: [ExpenseEntry]
    let selectedDay: Date

    @Environment(\.dismiss) private var dismiss
    @State private var period = Period.month

    private enum Period: String, CaseIterable, Identifiable {
        case week, month
        var id: Self { self }

        var component: Calendar.Component {
            switch self {
            case .week: .weekOfYear
            case .month: .month
            }
        }

        var label: LocalizedStringKey {
            switch self {
            case .week: "Week"
            case .month: "Month"
            }
        }
    }

    var body: some View {
        let displayedEntries = periodEntries
        NavigationStack {
            List {
                Section {
                    Picker("Period", selection: $period) {
                        ForEach(Period.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    if let interval = Calendar.current.dateInterval(of: period.component, for: selectedDay),
                       let end = Calendar.current.date(byAdding: .day, value: -1, to: interval.end) {
                        Text("\(interval.start.formatted(.dateTime.month(.abbreviated).day())) – \(end.formatted(.dateTime.month(.abbreviated).day().year()))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                if displayedEntries.isEmpty {
                    ContentUnavailableView("No Expenses in This Period", systemImage: "chart.bar",
                                           description: Text("Add expenses to see spending by category."))
                        .listRowBackground(Color.clear)
                } else {
                    let currencies = Dictionary(grouping: displayedEntries, by: \.currencyCode)
                    ForEach(ExpenseTotal.amounts(for: displayedEntries)) { total in
                        categorySection(total: total, entries: currencies[total.currency] ?? [])
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background { WalletBackdrop() }
            .navigationTitle("Spending Insights")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { WalletMenuClose { dismiss() } }
            }
        }
    }

    private var periodEntries: [ExpenseEntry] {
        guard let interval = Calendar.current.dateInterval(of: period.component, for: selectedDay) else { return [] }
        return entries.filter { $0.occurredAt >= interval.start && $0.occurredAt < interval.end }
    }

    private func categorySection(total: ExpenseTotal, entries: [ExpenseEntry]) -> some View {
        let byCategory: [String: [ExpenseEntry]] = Dictionary(grouping: entries, by: { (entry: ExpenseEntry) -> String in entry.category })
        var unsorted: [CategoryTotal] = []
        for (key, values) in byCategory {
            var sum = Decimal.zero
            for value in values { sum += value.amount }
            unsorted.append(CategoryTotal(name: key, amount: sum))
        }
        let categories: [CategoryTotal] = unsorted.sorted { (lhs: CategoryTotal, rhs: CategoryTotal) -> Bool in
            if lhs.amount == rhs.amount {
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
            return lhs.amount > rhs.amount
        }
        let currency: String = total.currency
        let totalAmount: Decimal = total.amount
        return Section {
            ForEach(categories) { (category: CategoryTotal) in
                VStack(alignment: .leading, spacing: 7) {
                    WalletMenuValues {
                        Text(category.name).font(.headline)
                    } trailing: {
                        Text(category.amount, format: .currency(code: currency))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                    }
                    ProgressView(value: fraction(category.amount, of: totalAmount))
                        .tint(.teal)
                        .accessibilityHidden(true)
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
            }
        } header: {
            HStack {
                Text(total.currency)
                Spacer()
                Text(total.amount, format: .currency(code: total.currency))
            }
        }
    }

    private func fraction(_ amount: Decimal, of total: Decimal) -> Double {
        guard total > 0 else { return 0 }
        return min(NSDecimalNumber(decimal: amount / total).doubleValue, 1)
    }

    private struct CategoryTotal: Identifiable {
        let name: String
        let amount: Decimal
        var id: String { name }
    }
}

@MainActor
struct SpendingReceiptView: View {
    let date: Date
    let entries: [ExpenseSnapshot]
    var book: String?

    @Environment(\.dismiss) private var dismiss
    @State private var pdf: URL?
    @State private var exportError: String?
    @State private var preparingPDF = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    receiptHeader
                    Divider()
                    if entries.isEmpty {
                        Text("No expenses were recorded for this day.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(entries) { entry in
                            receiptLine(entry)
                        }
                    }
                    Divider()
                    ForEach(ExpenseTotal.amounts(for: entries)) { total in
                        WalletMenuValues {
                            Text("Total (\(total.currency))").font(.headline)
                        } trailing: {
                            Text(total.amount, format: .currency(code: total.currency))
                                .font(.headline.monospacedDigit())
                        }
                    }
                    if let exportError {
                        Text(exportError)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                .padding(20)
                .modifier(WalletGlassSurface(shape: RoundedRectangle(cornerRadius: 24)))
                .padding(18)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
            .background { WalletBackdrop() }
            .navigationTitle("Daily Receipt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { WalletMenuClose { dismiss() } }
                if !entries.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        if let pdf {
                            ShareLink(item: pdf) {
                                Label("Share PDF", systemImage: "square.and.arrow.up")
                            }
                            .accessibilityIdentifier("spending.receipt.share")
                        } else if preparingPDF {
                            ProgressView().accessibilityLabel("Preparing PDF")
                        } else {
                            Button("Make PDF", systemImage: "doc.badge.plus") {
                                Task { await preparePDF() }
                            }
                        }
                    }
                }
            }
            .task { if !entries.isEmpty { await preparePDF() } }
        }
    }

    private var receiptHeader: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("iWallet").font(.title2.bold())
            Text(date, format: .dateTime.weekday(.wide).month(.wide).day().year())
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if let book {
                Label(book, systemImage: "books.vertical")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityAddTraits(.isHeader)
    }

    private func receiptLine(_ entry: ExpenseSnapshot) -> some View {
        WalletMenuValues {
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.title).font(.headline)
                Text(entry.category).font(.footnote).foregroundStyle(.secondary)
            }
        } trailing: {
            Text(entry.amount, format: .currency(code: entry.currencyCode))
                .font(.subheadline.weight(.semibold).monospacedDigit())
        }
        .accessibilityElement(children: .combine)
    }

    private func preparePDF() async {
        guard pdf == nil, !preparingPDF else { return }
        preparingPDF = true
        exportError = nil
        defer { preparingPDF = false }

        let render = Task.detached(priority: .userInitiated) { [date, entries] in
            try ExpenseReceiptPDF.make(date: date, entries: entries)
        }
        do {
            let file = try await render.value
            if Task.isCancelled {
                try? FileManager.default.removeItem(at: file)
            } else {
                pdf = file
            }
        } catch {
            if !Task.isCancelled { exportError = error.localizedDescription }
        }
    }
}
