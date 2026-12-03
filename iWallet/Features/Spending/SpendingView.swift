import Observation
import SwiftData
import SwiftUI

@MainActor
struct SpendingView: View {
    var showReceiptOnOpen = false
    var onReceiptOpened: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @Query(sort: \ExpenseEntry.occurredAt, order: .reverse) private var storedExpenses: [ExpenseEntry]
    @State private var model = SpendingViewModel()
    @State private var sheet: SpendingSheet?
    @State private var openedInitialReceipt = false
    @ScaledMetric(relativeTo: .largeTitle) private var totalSize = 48.0

    var body: some View {
        let expenses = ExpenseLedger.uniqueEntries(from: storedExpenses)
        let dailyEntries = model.dailyEntries(in: expenses)
        let totals = ExpenseTotal.amounts(for: dailyEntries)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    dayControls
                    dailyTotal(totals, count: dailyEntries.count, books: ExpenseOptions.books(in: expenses))
                    historyActions
                    transactions(dailyEntries)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
                .frame(maxWidth: 740)
                .frame(maxWidth: .infinity)
            }
            .background { WalletBackdrop() }
            .navigationTitle("Spending")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    WalletMenuClose { dismiss() }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    moreActions(dailyEntries)
                    WalletMenuToolbarButton(icon: "plus", label: "Add Expense") { openEditor() }
                        .accessibilityIdentifier("spending.add")
                }
            }
            .sheet(item: $sheet, onDismiss: presentInitialReceipt) { route in
                destination(route, expenses: expenses)
            }
            .onChange(of: showReceiptOnOpen, initial: true) { _, requested in
                if requested { presentInitialReceipt() } else { openedInitialReceipt = false }
            }
        }
    }

    private var dayControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    model.moveDay(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(WalletGlassButtonStyle())
                .accessibilityLabel("Previous Day")

                Spacer(minLength: 0)
                Button {
                    sheet = .date
                } label: {
                    VStack(spacing: 3) {
                        if Calendar.current.isDateInToday(model.day) {
                            Text("Today").font(.headline)
                        } else {
                            Text(model.day, format: .dateTime.weekday(.wide)).font(.headline)
                        }
                        Text(model.day, format: .dateTime.month(.abbreviated).day().year())
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Choose a date")
                .accessibilityIdentifier("spending.date")
                Spacer(minLength: 0)

                Button {
                    model.moveDay(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                }
                .buttonStyle(WalletGlassButtonStyle())
                .accessibilityLabel("Next Day")
            }

            if !Calendar.current.isDateInToday(model.day) {
                Button("Back to Today", systemImage: "arrow.uturn.backward") {
                    model.selectDay(.now)
                }
                .font(.footnote.weight(.semibold))
                .buttonStyle(.borderless)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func dailyTotal(_ totals: [ExpenseTotal], count: Int, books: [String]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Daily Total")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.82))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .foregroundStyle(Color(red: 0.60, green: 0.91, blue: 0.79))
                    .accessibilityHidden(true)
            }

            if totals.isEmpty {
                totalLabel(.init(currency: "INR", amount: 0), prominent: true)
            } else {
                ForEach(Array(totals.enumerated()), id: \.element.id) { index, total in
                    totalLabel(total, prominent: index == 0)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(count == 1 ? "1 expense" : "\(count) expenses")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.80))
                Spacer(minLength: 0)
                bookFilter(books)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 28)
                .fill(LinearGradient(
                    colors: [
                        Color(red: 0.09, green: 0.24, blue: 0.25),
                        Color(red: 0.10, green: 0.15, blue: 0.28)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 28)
                .strokeBorder(.white.opacity(0.16), lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private func totalLabel(_ total: ExpenseTotal, prominent: Bool) -> some View {
        Text(total.amount, format: .currency(code: total.currency))
            .font(prominent ? .system(size: totalSize, weight: .semibold, design: .rounded) : .title3.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.43)
            .accessibilityIdentifier(prominent ? "spending.total" : "spending.total.\(total.currency)")
    }

    private func bookFilter(_ books: [String]) -> some View {
        Menu {
            Button {
                model.book = nil
            } label: {
                if model.book == nil {
                    Label("All Books", systemImage: "checkmark")
                } else {
                    Text("All Books")
                }
            }
            ForEach(books, id: \.self) { book in
                Button {
                    model.book = book
                } label: {
                    if model.book.map({ ExpenseOptions.matches($0, book) }) == true {
                        Label(book, systemImage: "checkmark")
                    } else {
                        Text(book)
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "books.vertical")
                    .accessibilityHidden(true)
                if let book = model.book { Text(book) } else { Text("All Books") }
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .font(.footnote.weight(.semibold))
            .lineLimit(1)
            .foregroundStyle(.white)
            .padding(.horizontal, 11)
            .frame(minHeight: 44)
            .background(.white.opacity(0.12), in: Capsule())
        }
        .accessibilityLabel("Filter by Book")
        .accessibilityValue(model.book ?? String(localized: "All Books"))
    }

    private var historyActions: some View {
        HStack(spacing: 10) {
            dashboardAction("History", icon: "clock.arrow.circlepath") { sheet = .history }
            dashboardAction("Insights", icon: "chart.bar.xaxis") { sheet = .insights }
        }
    }

    private func dashboardAction(_ title: LocalizedStringKey, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ViewThatFits(in: .horizontal) {
                Label(title, systemImage: icon)
                    .fixedSize(horizontal: true, vertical: false)
                Text(title)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.primary)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 48)
            .modifier(WalletGlassSurface(shape: RoundedRectangle(cornerRadius: 16), interactive: true))
        }
        .buttonStyle(.plain)
    }

    private func transactions(_ entries: [ExpenseEntry]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Expenses")
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if !entries.isEmpty {
                    Button("Receipt", systemImage: "receipt") { openReceipt(dailyEntries: entries) }
                        .font(.subheadline.weight(.semibold))
                        .buttonStyle(.borderless)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("spending.receipt.open")
                }
            }
            if entries.isEmpty {
                VStack(spacing: 16) {
                    WalletMenuEmpty(icon: "tray", title: "No Expenses", message: "Expenses recorded for this day appear here.")
                    Button("Add Expense", systemImage: "plus") { openEditor() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                }
                .padding(.vertical, 26)
                .frame(maxWidth: .infinity)
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(entries) { entry in
                        Button {
                            sheet = .edit(entry)
                        } label: {
                            ExpenseRow(entry: entry)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("spending.expense.\(entry.id.uuidString.lowercased())")
                    }
                }
            }
        }
    }

    private func moreActions(_ dailyEntries: [ExpenseEntry]) -> some View {
        Menu {
            Button("Import Transaction Alert", systemImage: "doc.on.clipboard") {
                sheet = .alertImport("")
            }
            Button("Jump to Date", systemImage: "calendar") { sheet = .date }
            Button("Daily Receipt", systemImage: "receipt") { openReceipt(dailyEntries: dailyEntries) }
                .disabled(dailyEntries.isEmpty)
            Button("Spending Settings", systemImage: "gearshape") { sheet = .reminder }
        } label: {
            Image(systemName: "ellipsis")
                .accessibilityLabel("Spending Options")
        }
        .accessibilityIdentifier("spending.options")
    }

    @ViewBuilder
    private func destination(_ route: SpendingSheet, expenses: [ExpenseEntry]) -> some View {
        switch route {
        case .add(let draft):
            NavigationStack {
                ExpenseEditorView(draft: draft, options: ExpenseOptions(expenses), onSave: showSavedExpense)
            }
        case .edit(let entry):
            NavigationStack {
                ExpenseEditorView(entry: entry, draft: ExpenseDraft(entry: entry), options: ExpenseOptions(expenses),
                                  onSave: showSavedExpense)
            }
        case .alertImport(let text):
            ExpenseAlertImportView(text: text, options: ExpenseOptions(expenses), onSave: showSavedExpense)
        case .date:
            ExpenseDateJumpView(day: model.day, onSelect: showDay)
        case .history:
            SpendingHistoryView(entries: model.entriesInBook(expenses), day: model.day, onSelect: showDay)
        case .insights:
            SpendingInsightsView(entries: model.entriesInBook(expenses), selectedDay: model.day)
        case .receipt(let date, let entries, let book):
            SpendingReceiptView(date: date, entries: entries, book: book)
        case .reminder:
            ExpenseReminderSettingsView()
        }
    }

    private func openEditor() {
        sheet = .add(model.newDraft())
    }

    private func showSavedExpense(_ entry: ExpenseEntry) {
        if model.book != nil { model.book = entry.book }
        showDay(entry.occurredAt)
    }

    private func showDay(_ day: Date) {
        model.selectDay(day)
        sheet = nil
    }

    private func openReceipt(dailyEntries: [ExpenseEntry]) {
        sheet = .receipt(date: model.day, entries: dailyEntries.map(\.snapshot), book: model.book)
    }

    private func presentInitialReceipt() {
        guard showReceiptOnOpen, !openedInitialReceipt, sheet == nil else { return }
        openedInitialReceipt = true
        model.selectDay(.now)
        model.book = nil
        openReceipt(dailyEntries: model.dailyEntries(in: ExpenseLedger.uniqueEntries(from: storedExpenses)))
        onReceiptOpened()
    }
}

private enum SpendingSheet: Identifiable {
    case add(ExpenseDraft), edit(ExpenseEntry), alertImport(String)
    case date, history, insights, reminder
    case receipt(date: Date, entries: [ExpenseSnapshot], book: String?)

    var id: String {
        switch self {
        case .add: "add"
        case .edit(let entry): "edit.\(entry.id)"
        case .alertImport: "alert"
        case .date: "date"
        case .history: "history"
        case .insights: "insights"
        case .receipt: "receipt"
        case .reminder: "reminder"
        }
    }
}

@MainActor
@Observable
private final class SpendingViewModel {
    private(set) var day = Calendar.current.startOfDay(for: .now)
    var book: String?

    func moveDay(by offset: Int) {
        guard let next = Calendar.current.date(byAdding: .day, value: offset, to: day) else { return }
        selectDay(next)
    }

    func selectDay(_ date: Date) {
        day = Calendar.current.startOfDay(for: date)
    }

    func dailyEntries(in entries: [ExpenseEntry]) -> [ExpenseEntry] {
        guard let end = Calendar.current.date(byAdding: .day, value: 1, to: day) else { return [] }
        let start = day
        let inDay = entries.lazy.drop(while: { $0.occurredAt >= end }).prefix(while: { $0.occurredAt >= start })
        guard let book else { return Array(inDay) }
        return Array(inDay.filter { ExpenseOptions.matches($0.book, book) })
    }

    func entriesInBook(_ entries: [ExpenseEntry]) -> [ExpenseEntry] {
        guard let book else { return entries }
        return entries.filter { ExpenseOptions.matches($0.book, book) }
    }

    func newDraft() -> ExpenseDraft {
        var draft = ExpenseDraft()
        draft.occurredAt = Calendar.current.isDateInToday(day) ? .now : day
        if let book { draft.book = book }
        return draft
    }
}
