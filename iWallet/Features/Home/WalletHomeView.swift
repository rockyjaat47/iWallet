import SwiftData
import SwiftUI
import UIKit

enum WalletDestination: String, Identifiable {
    case spending, orders, recurring, autofill, notifications, settings

    var id: String { rawValue }
}

struct WalletHomeView: View {
    var requestedCardID: UUID? = nil
    var onRequestHandled: () -> Void = {}
    let onOpen: (WalletDestination) -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(WalletSecurity.self) private var security
    @Query(sort: [SortDescriptor(\WalletCard.sortOrder), SortDescriptor(\WalletCard.createdAt)]) private var cards: [WalletCard]
    @AppStorage("wallet.hasAddedCard") private var hasAddedCard = false
    @AppStorage("wallet.cardPresentation") private var cardPresentation = CardPresentation.list
    @State private var model = WalletHomeViewModel()
    @State private var editorRoute: CardEditorRoute?
    @State private var viewerRoute: CardViewerRoute?
    @State private var pendingViewer: WalletCard?
    @State private var deleteCandidate: WalletCard?
    @State private var shareItem: WalletShareItem?
    @State private var showSearch = false
    @State private var dropTarget: UUID?
    @State private var consumedRequest: UUID?
    @FocusState private var searchFocused: Bool

    private let isiPad = UIDevice.current.userInterfaceIdiom == .pad
    private let isUITesting = ProcessInfo.processInfo.arguments.contains("--ui-testing")

    var body: some View {
        Group {
            if isiPad {
                tabletHome
            } else {
                phoneHome
            }
        }
        .sheet(item: $editorRoute, onDismiss: showSavedCard) { route in
            if #available(iOS 18, *), isiPad {
                editor(for: route).presentationSizing(.page)
            } else {
                editor(for: route)
            }
        }
        .fullScreenCover(item: $viewerRoute) { route in
            WalletCardViewer(card: route.card)
                .id(route.card.id)
        }
        .sheet(item: $shareItem, onDismiss: dismissShare) { item in
            WalletSharePreview(item: item)
        }
        .confirmationDialog(
            "Delete Card?",
            isPresented: Binding(
                get: { deleteCandidate != nil },
                set: { if !$0 { deleteCandidate = nil } }
            ),
            titleVisibility: .visible,
            presenting: deleteCandidate
        ) { card in
            Button("Delete", role: .destructive) {
                model.delete(card, in: context)
            }
        } message: { card in
            Text("Remove \(card.title) from iWallet?")
        }
        .alert("iWallet", isPresented: Binding(
            get: { model.error != nil },
            set: { if !$0 { model.error = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.error ?? "")
        }
        .onChange(of: cards.map(\.id), initial: true) { _, _ in
            if !cards.isEmpty, !isUITesting {
                hasAddedCard = true
            }
            openRequestedCard()
        }
        .onChange(of: requestedCardID) { _, request in
            if request == nil { consumedRequest = nil }
            openRequestedCard()
        }
        .onChange(of: security.privacyGeneration) { _, _ in
            shareItem = nil
            if security.isLocked {
                editorRoute = nil
                pendingViewer = nil
                viewerRoute = nil
            }
        }
        .onDisappear(perform: removeShareFiles)
    }

    private var phoneHome: some View {
        ZStack {
            WalletBackdrop()
            VStack(spacing: 0) {
                phoneHeader
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 10)
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        dashboard
                        if cards.isEmpty {
                            emptyWallet
                        } else {
                            phoneCards
                        }
                    }
                    .frame(maxWidth: 650)
                    .padding(.horizontal, 20)
                    .padding(.top, 6)
                    .padding(.bottom, 28)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
    }

    private var phoneHeader: some View {
        HStack(alignment: .center, spacing: 9) {
            Text("iWallet")
                .font(.system(.largeTitle, design: .serif).weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
            addButton.buttonStyle(WalletGlassButtonStyle())
            ordersButton.buttonStyle(WalletGlassButtonStyle())
            destinationMenu(glass: true)
        }
    }

    private var tabletHome: some View {
        let cardsToShow = visibleCards
        let cardToShow = cardsToShow.first { $0.id == model.selectedID }
        let reorderingEnabled = canReorder
        return NavigationSplitView {
            List {
                Button {
                    onOpen(.spending)
                } label: {
                    Label("Spending", systemImage: "chart.bar.xaxis")
                        .font(.headline)
                        .frame(minHeight: 40)
                }
                .accessibilityIdentifier("wallet.sidebar.spending")

                if cards.isEmpty {
                    emptyWallet
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                } else {
                    searchControls(showPresentationButton: false)
                        .listRowBackground(Color.clear)
                    filterControls
                        .listRowBackground(Color.clear)

                    if cardsToShow.isEmpty {
                        emptyResults
                    } else {
                        ForEach(cardsToShow) { card in
                            cardButton(card, canReorder: reorderingEnabled) {
                                cardRow(card)
                            }
                            .accessibilityAddTraits(model.selectedID == card.id ? .isSelected : [])
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .background { WalletBackdrop() }
            .navigationTitle("iWallet")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    addButton
                    ordersButton
                    destinationMenu(glass: false)
                }
            }
            .navigationSplitViewColumnWidth(min: 240, ideal: 330, max: 440)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    dashboard
                    if let card = cardToShow {
                        Button {
                            select(card)
                        } label: {
                            WalletHomeCardPreview(card: card, showPrivateImages: !security.isEnabled)
                                .aspectRatio(1.65, contentMode: .fit)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens the full-screen card")

                        Button("View Card", systemImage: "arrow.up.left.and.arrow.down.right") {
                            select(card)
                        }
                        .buttonStyle(.borderedProminent)
                    } else {
                        ContentUnavailableView(
                            "Select a Card",
                            systemImage: "wallet.pass",
                            description: Text("Choose a card in the sidebar to open it full screen.")
                        )
                    }
                }
                .padding(24)
                .frame(maxWidth: 585)
                .frame(maxWidth: .infinity)
            }
            .background { WalletBackdrop() }
        }
        .navigationSplitViewStyle(.balanced)
    }

    private var dashboard: some View {
        WalletDashboard(
            cardCount: cards.count,
            favoriteCount: cards.lazy.filter(\.isFavorite).count,
            openSpending: { onOpen(.spending) },
            openOrders: { onOpen(.orders) }
        )
    }

    private var phoneCards: some View {
        let cardsToShow = visibleCards
        return VStack(alignment: .leading, spacing: 8) {
            searchControls(showPresentationButton: true)
            filterControls
            if cardsToShow.isEmpty {
                emptyResults
            } else if cardPresentation == .stack {
                cardStack(cardsToShow)
            } else {
                cardList(cardsToShow)
            }
        }
    }

    @ViewBuilder
    private var emptyWallet: some View {
        if !hasAddedCard || isUITesting {
            StarterCardView(add: addCard)
        } else {
            ContentUnavailableView {
                Label("No Cards", systemImage: "wallet.pass")
            } description: {
                Text("Add a card to keep it handy in iWallet.")
            } actions: {
                Button("Add Card", systemImage: "plus", action: addCard)
                    .buttonStyle(.borderedProminent)
            }
        }
    }

    private func cardStack(_ cards: [WalletCard]) -> some View {
        let reorderingEnabled = canReorder
        return LazyVStack(spacing: typeSize.isAccessibilitySize ? 10 : -108) {
            ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
                cardButton(card, canReorder: reorderingEnabled) {
                    WalletHomeCardPreview(card: card, showPrivateImages: !security.isEnabled)
                        .frame(height: cardHeight)
                        .shadow(color: .black.opacity(0.24), radius: 8, x: 0, y: 3)
                        .overlay {
                            if dropTarget == card.id {
                                RoundedRectangle(cornerRadius: 22)
                                    .strokeBorder(.tint, lineWidth: 3)
                                    .allowsHitTesting(false)
                            }
                        }
                }
                .zIndex(Double(index))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Cards")
    }

    private func cardList(_ cards: [WalletCard]) -> some View {
        let reorderingEnabled = canReorder
        return LazyVStack(spacing: 7) {
            ForEach(cards) { card in
                cardButton(card, canReorder: reorderingEnabled) {
                    cardRow(card)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 14))
                        .overlay {
                            RoundedRectangle(cornerRadius: 14)
                                .strokeBorder(.primary.opacity(0.08))
                                .allowsHitTesting(false)
                        }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Cards")
    }

    private func cardButton<Label: View>(
        _ card: WalletCard,
        canReorder: Bool,
        @ViewBuilder label: () -> Label
    ) -> some View {
        Button { select(card) } label: { label() }
            .buttonStyle(.plain)
            .accessibilityIdentifier("wallet.card.\(card.id.uuidString.lowercased())")
            .contextMenu { cardActions(for: card) }
            .modifier(CardReorderModifier(card: card, target: $dropTarget, isEnabled: canReorder, move: move))
    }

    private func cardRow(_ card: WalletCard) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(LinearGradient(colors: card.theme.colors, startPoint: .bottomLeading, endPoint: .topTrailing))
                Image(systemName: card.type.icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 46, height: 35)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(card.title).font(.subheadline.weight(.semibold))
                if card.displayFields.contains(.issuer), !card.issuer.isEmpty {
                    Text(card.issuer)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                } else if let category = card.categoryName {
                    Text(category)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text(card.type.label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if card.type == .payment, card.displayFields.contains(.last4), !card.last4.isEmpty {
                Text("•••• \(card.last4)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if card.isFavorite {
                Image(systemName: "star.fill")
                    .foregroundStyle(.tint)
                    .font(.caption)
                    .accessibilityLabel("Favorite")
            }
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 4)
        .frame(minHeight: 45)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .overlay {
            if dropTarget == card.id {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(.tint, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    private var filterControls: some View {
        let choices = filters
        if choices.count > 1 {
            let selection = choices.contains(model.filter) ? model.filter : .all
            ScrollView(.horizontal) {
                LazyHStack(spacing: 8) {
                    ForEach(choices) { filter in
                        let isSelected = selection == filter
                        Button {
                            model.filter = filter
                        } label: {
                            filterLabel(for: filter)
                                .font(.subheadline.weight(isSelected ? .bold : .medium))
                                .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                                .lineLimit(1)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 44)
                                .background(
                                    isSelected ? Color.accentColor.opacity(0.12) : .clear,
                                    in: Capsule()
                                )
                                .modifier(WalletGlassSurface(shape: Capsule(), interactive: true))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                        .accessibilityIdentifier(filter.accessibilityID)
                    }
                }
                .padding(.vertical, 3)
            }
            .scrollIndicators(.hidden)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Card Categories")
        }
    }

    @ViewBuilder
    private func filterLabel(for filter: WalletCardFilter) -> some View {
        switch filter {
        case .all: Text("All")
        case .favorites: Label("Favorites", systemImage: "star")
        case .category(let name): Text(name)
        }
    }

    @ViewBuilder
    private var emptyResults: some View {
        let query = model.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty {
            ContentUnavailableView("No Cards in This Category", systemImage: "square.stack")
        } else {
            ContentUnavailableView.search(text: query)
        }
    }

    private func searchControls(showPresentationButton: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Cards")
                    .font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if showPresentationButton { presentationButton }
                searchButton.keyboardShortcut("f", modifiers: [.command])
            }

            if showSearch {
                @Bindable var model = model
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    TextField("Search cards", text: $model.searchText)
                        .focused($searchFocused)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .task { searchFocused = true }
                    if !model.searchText.isEmpty {
                        Button("Clear Search", systemImage: "xmark.circle.fill") {
                            model.searchText = ""
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                    }
                }
                .padding(10)
                .modifier(WalletGlassSurface(shape: RoundedRectangle(cornerRadius: 14)))
            }
        }
    }

    private var presentationButton: some View {
        Button {
            cardPresentation = cardPresentation == .stack ? .list : .stack
        } label: {
            if cardPresentation == .stack {
                Label("Show Card List", systemImage: "list.bullet")
            } else {
                Label("Show Card Stack", systemImage: "square.stack")
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(WalletGlassButtonStyle())
        .accessibilityIdentifier("wallet.cards.presentation")
    }

    private var searchButton: some View {
        Button {
            showSearch.toggle()
            if !showSearch {
                model.searchText = ""
            }
        } label: {
            Label("Search Cards", systemImage: showSearch ? "xmark" : "magnifyingglass")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(WalletGlassButtonStyle())
        .accessibilityIdentifier("wallet.search")
    }

    private var addButton: some View {
        Button(action: addCard) {
            Label("Add Card", systemImage: "plus")
        }
        .labelStyle(.iconOnly)
        .accessibilityIdentifier("wallet.add")
        .keyboardShortcut("n", modifiers: [.command])
    }

    private var ordersButton: some View {
        Button { onOpen(.orders) } label: {
            Label("Orders", systemImage: "shippingbox")
        }
        .labelStyle(.iconOnly)
        .accessibilityIdentifier("wallet.orders")
    }

    private func destinationMenu(glass: Bool) -> some View {
        Menu {
            Button("Pre-Authorised Payments", systemImage: "arrow.clockwise", action: { onOpen(.recurring) })
            Button("AutoFill", systemImage: "creditcard", action: { onOpen(.autofill) })
            Button("Notifications", systemImage: "bell", action: { onOpen(.notifications) })
            Button("Settings", systemImage: "gearshape", action: { onOpen(.settings) })
        } label: {
            if glass {
                Label("More Options", systemImage: "ellipsis")
                    .labelStyle(.iconOnly)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                    .modifier(WalletGlassSurface(shape: Circle(), interactive: true))
            } else {
                Label("More Options", systemImage: "ellipsis")
                    .labelStyle(.iconOnly)
            }
        }
        .accessibilityIdentifier("wallet.menu")
    }

    @ViewBuilder
    private func cardActions(for card: WalletCard) -> some View {
        Button("Edit", systemImage: "pencil") {
            Task {
                guard await security.authorizeReveal() else { return }
                editorRoute = CardEditorRoute(card: card)
            }
        }
        Button("Duplicate", systemImage: "plus.square.on.square") {
            model.duplicate(card, in: context)
        }
        Button("Share", systemImage: "square.and.arrow.up") {
            Task {
                guard await security.authorizeReveal() else { return }
                shareItem = model.prepareShare(for: card)
            }
        }
        if card.isFavorite {
            Button("Remove from Favorites", systemImage: "star.slash") {
                model.setFavorite(false, for: card, in: context)
            }
        } else {
            Button("Add to Favorites", systemImage: "star") {
                model.setFavorite(true, for: card, in: context)
            }
        }

        if canReorder, let position = cards.firstIndex(where: { $0.id == card.id }) {
            if position > 0 {
                Button("Move Up", systemImage: "arrow.up") {
                    move([card.id.uuidString], onto: cards[position - 1])
                }
            }
            if position < cards.count - 1 {
                Button("Move Down", systemImage: "arrow.down") {
                    move([card.id.uuidString], onto: cards[position + 1])
                }
            }
        }

        Button("Delete", systemImage: "trash", role: .destructive) {
            deleteCandidate = card
        }
    }

    private var visibleCards: [WalletCard] {
        model.filtered(from: cards, filter: activeFilter)
    }

    private var filters: [WalletCardFilter] {
        model.filters(from: cards)
    }

    private var activeFilter: WalletCardFilter {
        if model.filter == .all { return .all }
        return filters.contains(model.filter) ? model.filter : .all
    }

    private var canReorder: Bool {
        activeFilter == .all && model.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var cardHeight: CGFloat {
        if typeSize.isAccessibilitySize { return 220 }
        return widthClass == .regular ? 219 : 184
    }

    private func editor(for route: CardEditorRoute) -> some View {
        AddCardView(card: route.card) { saved in
            hasAddedCard = true
            model.searchText = ""
            model.filter = .all
            pendingViewer = saved
        }
    }

    private func showSavedCard() {
        guard !security.isLocked else { return }
        if openRequestedCard() {
            pendingViewer = nil
            return
        }
        guard let pendingViewer else { return }
        self.pendingViewer = nil
        select(pendingViewer)
    }

    private func addCard() {
        editorRoute = CardEditorRoute(card: nil)
    }

    private func select(_ card: WalletCard) {
        searchFocused = false
        model.selectedID = card.id
        viewerRoute = CardViewerRoute(card: card)
    }

    @discardableResult
    private func openRequestedCard() -> Bool {
        guard let requestedCardID, requestedCardID != consumedRequest,
              !security.isLocked, editorRoute == nil, shareItem == nil,
              let card = cards.first(where: { $0.id == requestedCardID }) else { return false }
        consumedRequest = requestedCardID
        model.searchText = ""
        model.filter = .all
        select(card)
        onRequestHandled()
        return true
    }

    @discardableResult
    private func move(_ identifiers: [String], onto card: WalletCard) -> Bool {
        guard canReorder,
              identifiers.count == 1, let identifier = UUID(uuidString: identifiers[0]),
              identifier != card.id,
              let originIndex = cards.firstIndex(where: { $0.id == identifier }),
              let targetIndex = cards.firstIndex(where: { $0.id == card.id }) else { return false }

        var reordered = cards
        let movedCard = reordered.remove(at: originIndex)
        reordered.insert(movedCard, at: targetIndex)
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
            model.reorder(reordered, in: context)
        }
        return true
    }

    private func removeShareFiles() {
        model.removeShareFiles()
    }

    private func dismissShare() {
        removeShareFiles()
        openRequestedCard()
    }
}

private enum CardPresentation: String {
    case list, stack
}

private struct CardEditorRoute: Identifiable {
    let id = UUID()
    let card: WalletCard?
}

private struct CardViewerRoute: Identifiable {
    let card: WalletCard
    var id: UUID { card.id }
}

private struct CardReorderModifier: ViewModifier {
    let card: WalletCard
    @Binding var target: UUID?
    let isEnabled: Bool
    let move: ([String], WalletCard) -> Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isEnabled {
            content
                .draggable(card.id.uuidString)
                .dropDestination(for: String.self) { items, _ in
                    move(items, card)
                } isTargeted: { focused in
                    if focused {
                        target = card.id
                    } else if target == card.id {
                        target = nil
                    }
                }
        } else {
            content
        }
    }
}
