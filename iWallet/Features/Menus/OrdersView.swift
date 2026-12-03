import Combine
import CoreData
import SwiftData
import SwiftUI
import UIKit

@MainActor
struct OrdersView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @State private var searchModel = OrderSearchModel()
    @State private var rows: [OrderListRow] = []
    @State private var displayedKey: OrderLoadKey?
    @State private var revision = 0
    @State private var nextOffset: Int?
    @State private var loadingMore: Task<Void, Never>?
    @State private var loadFailed = false
    @State private var nextPageFailed = false
    @State private var editor: OrderEditorRoute?
    @State private var showingAbout = false
    @State private var saveError = false
    @FocusState private var searchFocused: Bool

    private var loadKey: OrderLoadKey {
        OrderLoadKey(
            term: searchModel.query.trimmingCharacters(in: .whitespacesAndNewlines),
            revision: revision,
            locale: locale
        )
    }

    var body: some View {
        let key = loadKey
        NavigationStack {
            orderContent
            .safeAreaInset(edge: .bottom, spacing: 0) { searchBar }
            .modifier(WalletMenuCanvas())
            .navigationTitle("Orders")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { WalletMenuClose { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    WalletMenuToolbarButton(icon: "plus", label: "Add Order") {
                        searchModel.stop()
                        editor = OrderEditorRoute(order: nil)
                    }
                    .accessibilityIdentifier("addOrder")
                }
            }
            .sheet(item: $editor) { route in
                OrderEditorView(order: route.order)
            }
            .sheet(isPresented: $showingAbout) { ordersAbout }
            .alert("Couldn’t Update Order", isPresented: $saveError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(WalletMenuError().localizedDescription)
            }
            .alert("Voice Search Unavailable", isPresented: Binding(
                get: { searchModel.issue != nil },
                set: { if !$0 { searchModel.issue = nil } }
            )) {
                if searchModel.issue == .permission {
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                }
                Button("OK", role: .cancel) { searchModel.issue = nil }
            } message: {
                if let issue = searchModel.issue { Text(issue.message) }
            }
        }
        .task(id: key) { await loadFirstPage(key) }
        .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave).receive(on: DispatchQueue.main)) { notification in
            guard let savedContext = notification.object as? ModelContext,
                  savedContext.container === context.container else { return }
            refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSPersistentStoreRemoteChange).receive(on: DispatchQueue.main)) { _ in
            refresh()
        }
        .onDisappear {
            searchModel.stop()
            cancelNextPage()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { searchModel.stop() }
        }
        .onChange(of: searchFocused) { _, focused in
            if focused { searchModel.stop() }
        }
    }

    @ViewBuilder
    private var orderContent: some View {
        if loadFailed {
            ContentUnavailableView {
                Label("Couldn’t Load Orders", systemImage: "exclamationmark.circle")
            } description: {
                EmptyView()
            } actions: {
                Button("Try Again", action: refresh)
                    .buttonStyle(WalletGlassButtonStyle())
            }
        } else if displayedKey == nil {
            ProgressView("Loading Orders")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let displayedKey, !displayedKey.term.isEmpty, rows.isEmpty {
            ContentUnavailableView.search(text: displayedKey.term)
        } else if rows.isEmpty {
            ScrollView {
                VStack(spacing: 22) {
                    WalletMenuEmpty(icon: "shippingbox", title: "No Orders",
                                    message: "Add orders to keep their status and tracking details together.")
                    Button("Learn More") {
                        searchModel.stop()
                        showingAbout = true
                    }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(WalletGlassButtonStyle())
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 34)
                .containerRelativeFrame(.vertical, alignment: .center)
            }
            .defaultScrollAnchor(.center)
        } else {
            List {
                ForEach(rows) { order in
                    Button {
                        edit(order)
                    } label: {
                        orderRow(order)
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                    .swipeActions {
                        Button(role: .destructive) { delete(order) } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
                if nextOffset != nil {
                    Button {
                        loadNextPage()
                    } label: {
                        if loadingMore != nil {
                            ProgressView()
                                .accessibilityLabel("Loading Orders")
                        } else {
                            Text(nextPageFailed ? "Try Again" : "Load More Orders")
                        }
                    }
                    .buttonStyle(WalletGlassButtonStyle())
                    .disabled(loadingMore != nil)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .accessibilityIdentifier("loadMoreOrders")
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    private var searchBar: some View {
        @Bindable var searchModel = searchModel
        return HStack(spacing: 10) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Search Orders", text: $searchModel.query)
                    .focused($searchFocused)
                    .submitLabel(.search)
                    .accessibilityIdentifier("orderSearch")
                if !searchModel.query.isEmpty {
                    Button {
                        searchModel.stop()
                        searchModel.query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear Search")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .frame(minHeight: 52)
            .modifier(WalletGlassSurface(shape: Capsule()))

            Button {
                searchFocused = false
                if searchModel.isActive {
                    searchModel.stop()
                } else {
                    searchModel.start()
                }
            } label: {
                Image(systemName: searchModel.isActive ? "stop.circle.fill" : "mic")
                    .foregroundStyle(searchModel.isActive ? Color.red : Color.primary)
            }
            .buttonStyle(WalletGlassButtonStyle())
            .accessibilityLabel(searchModel.isActive ? "Stop Dictation" : "Dictate Search")
        }
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
        .padding(.top, 6)
    }

    private func orderRow(_ order: OrderListRow) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            WalletMenuValues {
                Text(order.merchant).font(.headline)
            } trailing: {
                Text(order.amount, format: .currency(code: order.currencyCode))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
            }
            WalletMenuValues {
                Text(order.date, format: .dateTime.month(.abbreviated).day().year())
            } trailing: {
                Text(order.status.label).foregroundStyle(.tint)
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            if !order.trackingNote.isEmpty {
                Text(order.trackingNote)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .modifier(WalletMenuRecordSurface())
        .accessibilityElement(children: .combine)
    }

    private var ordersAbout: some View {
        NavigationStack {
            List {
                Label("Save an order with the merchant, price, date and status.", systemImage: "shippingbox")
                Label("Add a tracking number or carrier details in the tracking note.", systemImage: "number")
                Label("Search your saved orders by merchant, status or tracking information.", systemImage: "magnifyingglass")
            }
            .scrollContentBackground(.hidden)
            .modifier(WalletMenuCanvas())
            .navigationTitle("About Orders")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    WalletMenuClose { showingAbout = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func refresh() {
        revision &+= 1
    }

    private func loadFirstPage(_ key: OrderLoadKey) async {
        cancelNextPage()
        loadFailed = false
        nextPageFailed = false
        do {
            if !key.term.isEmpty {
                try await Task.sleep(for: .milliseconds(220))
            }
            let page = try await OrderFeed.load(from: context.container, term: key.term, locale: key.locale)
            try Task.checkCancellation()
            guard key == loadKey else { return }
            rows = page.rows
            nextOffset = page.nextOffset
            displayedKey = key
        } catch is CancellationError {
            return
        } catch {
            if key == loadKey { loadFailed = true }
        }
    }

    private func loadNextPage() {
        guard loadingMore == nil, let offset = nextOffset, let key = displayedKey, key == loadKey else { return }
        nextPageFailed = false
        loadingMore = Task {
            defer {
                if !Task.isCancelled { loadingMore = nil }
            }
            do {
                let page = try await OrderFeed.load(from: context.container, term: key.term, locale: key.locale, offset: offset)
                try Task.checkCancellation()
                guard key == loadKey else { return }
                var identifiers = Set(rows.map(\.id))
                rows.append(contentsOf: page.rows.filter { identifiers.insert($0.id).inserted })
                nextOffset = page.nextOffset
            } catch is CancellationError {
                return
            } catch {
                if key == loadKey { nextPageFailed = true }
            }
        }
    }

    private func cancelNextPage() {
        loadingMore?.cancel()
        loadingMore = nil
    }

    private func edit(_ order: OrderListRow) {
        searchModel.stop()
        do {
            guard let record = try fetchOrder(order.id) else {
                refresh()
                return
            }
            editor = OrderEditorRoute(order: record)
        } catch {
            saveError = true
        }
    }

    private func delete(_ order: OrderListRow) {
        do {
            guard let record = try fetchOrder(order.id) else {
                refresh()
                return
            }
            context.delete(record)
            try context.save()
        } catch {
            context.rollback()
            saveError = true
        }
    }

    private func fetchOrder(_ id: UUID) throws -> WalletOrder? {
        var descriptor = FetchDescriptor<WalletOrder>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }
}

private struct OrderLoadKey: Equatable {
    let term: String
    let revision: Int
    let locale: Locale
}

private struct OrderEditorRoute: Identifiable {
    let id = UUID()
    let order: WalletOrder?
}

@MainActor
private struct OrderEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.modelContext) private var context
    let order: WalletOrder?
    @State private var merchant: String
    @State private var date: Date
    @State private var amount: String
    @State private var currencyCode: String
    @State private var status: OrderStatus
    @State private var trackingNote: String
    @State private var saveError = false

    init(order: WalletOrder?) {
        self.order = order
        _merchant = State(initialValue: order?.merchant ?? "")
        _date = State(initialValue: order?.date ?? .now)
        _amount = State(initialValue: order.map { WalletMoneyFields.display($0.amount) } ?? "")
        _currencyCode = State(initialValue: order?.currencyCode ?? Locale.current.currency?.identifier ?? "USD")
        _status = State(initialValue: order?.status ?? .placed)
        _trackingNote = State(initialValue: order?.trackingNote ?? "")
    }

    private var merchantName: String { merchant.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var validAmount: Decimal? { WalletMoneyFields.parse(amount, locale: locale) }

    var body: some View {
        NavigationStack {
            Form {
                Section("Order Details") {
                    TextField("Merchant", text: $merchant)
                        .textContentType(.organizationName)
                        .accessibilityIdentifier("orderMerchant")
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                    WalletMoneyFields(amount: $amount, currencyCode: $currencyCode)
                    Picker("Status", selection: $status) {
                        ForEach(OrderStatus.allCases, id: \.self) { status in
                            Text(status.label).tag(status)
                        }
                    }
                }
                Section("Tracking") {
                    TextField("Tracking note", text: $trackingNote, axis: .vertical)
                        .lineLimit(3...6)
                        .accessibilityIdentifier("orderTrackingNote")
                }
            }
            .scrollContentBackground(.hidden)
            .modifier(WalletMenuCanvas())
            .navigationTitle(order == nil ? "Add Order" : "Edit Order")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(merchantName.isEmpty || validAmount == nil)
                        .accessibilityIdentifier("saveOrder")
                }
            }
            .alert("Couldn’t Save Order", isPresented: $saveError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(WalletMenuError().localizedDescription)
            }
        }
    }

    private func save() {
        guard !merchantName.isEmpty, let validAmount else { return }
        let record = order ?? WalletOrder()
        record.merchant = merchantName
        record.date = date
        record.amount = validAmount
        record.currencyCode = currencyCode
        record.status = status
        record.trackingNote = trackingNote.trimmingCharacters(in: .whitespacesAndNewlines)
        if order == nil { context.insert(record) }
        do {
            try context.save()
            dismiss()
        } catch {
            context.rollback()
            saveError = true
        }
    }
}
