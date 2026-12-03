import SwiftUI
import UIKit

struct WalletCardViewer: View {
    let card: WalletCard

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(WalletSecurity.self) private var security

    @State private var model = CardDetailViewModel()
    @State private var showSearch = false
    @State private var hasEntered = false
    @State private var searchText = ""
    @State private var showingBack = false
    @State private var showBarcode = false
    @State private var wasBackgrounded = false
    @State private var zoom: CGFloat = 1
    @State private var pan = CGSize.zero
    @GestureState private var currentMagnification: CGFloat = 1
    @GestureState private var currentPan = CGSize.zero
    @FocusState private var searchFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if !hasActiveSearch {
                    cardSurface
                    sideControls
                    protectedContentStatus
                    if (!showingBack || model.backImage != nil), let barcode = model.barcodeImage {
                        barcodeButton(barcode, compact: false)
                    }
                }
                fields
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 36)
            .frame(maxWidth: 660)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 12) {
                heading
                if showSearch { searchBar }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            .background(.regularMaterial)
        }
        .background { WalletBackdrop() }
        .task(id: card.id) {
            await animateEntrance()
            guard !Task.isCancelled else { return }
            await openProtectedContent()
        }
        .onChange(of: security.privacyGeneration) { _, _ in hidePrivateContent() }
        .onChange(of: security.isLocked) { _, locked in
            if locked {
                hidePrivateContent()
                dismiss()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { wasBackgrounded = true }
            if phase == .active, wasBackgrounded {
                wasBackgrounded = false
                Task { await openProtectedContent() }
            }
        }
        .fullScreenCover(isPresented: $showBarcode) {
            if let barcode = model.barcodeImage {
                StoreBarcodeView(image: barcode, title: card.title, format: card.barcodeFormat)
            }
        }
    }

    private var heading: some View {
        HStack(spacing: 10) {
            Button {
                hidePrivateContent()
                dismiss()
            } label: {
                Label("Close Card", systemImage: "xmark")
            }
            .labelStyle(.iconOnly)
            .buttonStyle(WalletGlassButtonStyle())
            .accessibilityIdentifier("wallet.detail.close")
            .keyboardShortcut(.cancelAction)

            Text(card.title)
                .font(.title2.bold())
                .lineLimit(2)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("wallet.detail.title")

            Button {
                showSearch.toggle()
                if !showSearch {
                    searchText = ""
                    searchFocused = false
                }
            } label: {
                Label("Search Card", systemImage: "magnifyingglass")
            }
            .labelStyle(.iconOnly)
            .buttonStyle(WalletGlassButtonStyle())
            .accessibilityIdentifier("wallet.detail.search")
            .keyboardShortcut("f", modifiers: [.command])
        }
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Search this card", text: $searchText)
                .focused($searchFocused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .task { searchFocused = true }
            if !searchText.isEmpty {
                Button("Clear Search", systemImage: "xmark.circle.fill") { searchText = "" }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private var cardSurface: some View {
        let angle: Double = showingBack ? -180 : 0
        return ZStack {
            frontFace
                .modifier(CardFlip(angle: angle, back: false))
                .accessibilityHidden(showingBack)
                .allowsHitTesting(!showingBack)
            backFace
                .modifier(CardFlip(angle: angle, back: true))
                .accessibilityHidden(!showingBack)
                .allowsHitTesting(showingBack)
        }
        .aspectRatio(1.65, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .rotation3DEffect(.degrees(hasEntered || reduceMotion ? 0 : 72), axis: (x: 0, y: 1, z: 0), perspective: 0.56)
        .opacity(hasEntered || reduceMotion ? 1 : 0.42)
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 22).onEnded { value in
                let horizontal = value.translation.width
                let vertical = value.translation.height
                guard zoom <= 1, abs(horizontal) >= 35, abs(horizontal) > abs(vertical) * 1.35 else { return }
                turnCard(toBack: horizontal < 0)
            },
            including: zoom > 1 ? .none : .all
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("wallet.detail.face")
        .accessibilityAction(named: Text("Show Back")) { turnCard(toBack: true) }
        .accessibilityAction(named: Text("Show Front")) { turnCard(toBack: false) }
    }

    @ViewBuilder
    private var frontFace: some View {
        if let image = model.frontImage {
            imageFace(image, label: "Card front")
        } else {
            WalletCardFace(
                title: card.title,
                issuer: card.displayFields.contains(.issuer) ? card.issuer : "",
                type: card.type,
                theme: card.theme,
                logo: model.logoImage,
                last4: card.displayFields.contains(.last4) ? card.last4 : nil,
                isFavorite: card.isFavorite,
                design: card.design,
                backgroundImage: model.backgroundImage
            )
        }
    }

    @ViewBuilder
    private var backFace: some View {
        if let image = model.backImage {
            imageFace(image, label: "Card back")
        } else {
            ZStack {
                LinearGradient(colors: card.theme.colors, startPoint: .bottomLeading, endPoint: .topTrailing)
                Color.black.opacity(0.30)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: card.type.icon).accessibilityHidden(true)
                        Text(card.issuer.isEmpty ? card.title : card.issuer)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Spacer(minLength: 0)
                    }
                    .font(.subheadline.weight(.semibold))
                    Spacer(minLength: 0)
                    if let barcode = model.barcodeImage {
                        barcodeButton(barcode, compact: true)
                    } else {
                        Text(card.programName.isEmpty ? String(localized: card.type.label) : card.programName)
                            .font(.title3.weight(.semibold))
                            .lineLimit(2)
                            .minimumScaleFactor(0.64)
                        if let category = card.categoryName, !category.isEmpty {
                            Text(category).font(.caption).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.white)
                .padding(16)
            }
            .accessibilityIdentifier("wallet.detail.back")
        }
    }

    private func imageFace(_ image: UIImage, label: LocalizedStringKey) -> some View {
        GeometryReader { geometry in
            let scale = max(1, min(5, zoom * currentMagnification))
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(width: geometry.size.width, height: geometry.size.height)
                .scaleEffect(scale)
                .offset(clampedPan(
                    CGSize(width: pan.width + currentPan.width, height: pan.height + currentPan.height),
                    scale: scale, imageSize: image.size, viewport: geometry.size
                ))
                .gesture(
                    MagnifyGesture()
                        .updating($currentMagnification) { value, state, _ in
                            state = value.magnification
                        }
                        .onEnded { value in
                            zoom = min(5, max(1, zoom * value.magnification))
                            pan = clampedPan(pan, scale: zoom, imageSize: image.size, viewport: geometry.size)
                        }
                )
                .simultaneousGesture(
                    DragGesture()
                        .updating($currentPan) { value, state, _ in
                            state = value.translation
                        }
                        .onEnded { value in
                            pan = clampedPan(
                                CGSize(width: pan.width + value.translation.width, height: pan.height + value.translation.height),
                                scale: zoom, imageSize: image.size, viewport: geometry.size
                            )
                        },
                    including: zoom > 1 ? .gesture : .none
                )
                .onTapGesture(count: 2) {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                        zoom = zoom > 1 ? 1 : 2
                        pan = .zero
                    }
                }
                .accessibilityLabel(label)
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: zoom = min(5, zoom + 0.5)
                    case .decrement: zoom = max(1, zoom - 0.5)
                    @unknown default: break
                    }
                }
        }
        .background(.black)
    }

    private var sideControls: some View {
        HStack(spacing: 12) {
            Group {
                if showingBack { Text("Back") } else { Text("Front") }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("wallet.detail.side")

            Spacer(minLength: 0)
            Button {
                turnCard(toBack: !showingBack)
            } label: {
                Label {
                    if showingBack { Text("Show Front") } else { Text("Show Back") }
                } icon: {
                    Image(systemName: "arrow.left.arrow.right")
                }
                .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(WalletGlassButtonStyle())
            .accessibilityIdentifier("wallet.detail.flip")
        }
    }

    private func barcodeButton(_ barcode: UIImage, compact: Bool) -> some View {
        Button {
            showBarcode = true
        } label: {
            VStack(spacing: 8) {
                Image(uiImage: barcode)
                    .resizable()
                    .interpolation(.none)
                    .scaledToFit()
                    .frame(maxWidth: compact ? 232 : 340, maxHeight: compact ? 66 : 148)
                    .accessibilityHidden(true)
                if !compact {
                    Label("Open Full-Screen Barcode", systemImage: "arrow.up.left.and.arrow.down.right")
                        .font(.subheadline.weight(.semibold))
                }
            }
            .padding(compact ? 8 : 16)
            .frame(maxWidth: .infinity)
            .foregroundStyle(.black)
            .background(.white, in: RoundedRectangle(cornerRadius: compact ? 10 : 16))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open Full-Screen Barcode")
        .accessibilityIdentifier("wallet.detail.barcode")
    }

    @ViewBuilder
    private var protectedContentStatus: some View {
        if model.isPreparing {
            ProgressView("Opening card details")
                .font(.subheadline)
        } else if model.authenticationNeeded {
            Button("Unlock Card Details", systemImage: "lock.open") {
                Task { await openProtectedContent() }
            }
            .buttonStyle(WalletGlassButtonStyle())
            .accessibilityIdentifier("wallet.detail.reveal")
        } else if let message = model.contentError {
            Label(message, systemImage: "exclamationmark.circle")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var fields: some View {
        let rows = model.rows(for: card, query: searchText)
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(hasActiveSearch ? "Search Results" : "Card Details")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(rows) { field in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(field.label)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                            if let value = field.localizedValue {
                                Text(value).textSelection(.enabled)
                            } else {
                                Text(field.value).textSelection(.enabled)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .accessibilityElement(children: .combine)
                        if field.id != rows.last?.id {
                            Divider().padding(.leading, 16)
                        }
                    }
                }
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        } else if hasActiveSearch {
            ContentUnavailableView.search(text: searchText)
        }
    }

    private var hasActiveSearch: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var hasPrivateContent: Bool {
        card.barcodeFormat != nil || card.hasMemberNumber || card.frontImage != nil ||
            card.backImage != nil || card.logoImage != nil || card.backgroundImage != nil
    }

    private func animateEntrance() async {
        guard !hasEntered else { return }
        if reduceMotion {
            hasEntered = true
            return
        }
        try? await Task.sleep(for: .milliseconds(90))
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.34)) { hasEntered = true }
    }

    private func openProtectedContent() async {
        guard hasPrivateContent, !model.isRevealed, !model.isPreparing, !security.isLocked else { return }
        let generation = security.privacyGeneration
        model.isPreparing = true
        defer { model.isPreparing = false }
        let allowed = await security.authorizeReveal()
        guard !Task.isCancelled, generation == security.privacyGeneration, !security.isLocked else { return }
        if allowed {
            model.reveal(card)
        } else {
            model.authenticationNeeded = true
        }
    }

    private func turnCard(toBack back: Bool) {
        guard showingBack != back else { return }
        zoom = 1
        pan = .zero
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.36)) {
            showingBack = back
        }
    }

    private func clampedPan(_ offset: CGSize, scale: CGFloat, imageSize: CGSize, viewport: CGSize) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0 else { return .zero }
        let fit = min(viewport.width / imageSize.width, viewport.height / imageSize.height)
        let xLimit = max(0, (imageSize.width * fit * scale - viewport.width) / 2)
        let yLimit = max(0, (imageSize.height * fit * scale - viewport.height) / 2)
        return CGSize(
            width: min(xLimit, max(-xLimit, offset.width)),
            height: min(yLimit, max(-yLimit, offset.height))
        )
    }

    private func hidePrivateContent() {
        showBarcode = false
        showingBack = false
        zoom = 1
        pan = .zero
        searchText = ""
        model.hide()
    }
}

@MainActor
@Observable
private final class CardDetailViewModel {
    var isPreparing = false
    var authenticationNeeded = false
    private(set) var isRevealed = false
    private(set) var barcodeImage: UIImage?
    private(set) var frontImage: UIImage?
    private(set) var backImage: UIImage?
    private(set) var logoImage: UIImage?
    private(set) var backgroundImage: UIImage?
    private(set) var contentError: String?
    private var secrets = CardSecrets()

    func reveal(_ card: WalletCard) {
        isRevealed = true
        authenticationNeeded = false
        frontImage = thumbnail(for: card.frontImage)
        backImage = thumbnail(for: card.backImage)
        logoImage = thumbnail(for: card.logoImage)
        backgroundImage = thumbnail(for: card.backgroundImage)
        if (card.frontImage != nil && frontImage == nil) || (card.backImage != nil && backImage == nil) ||
            (card.logoImage != nil && logoImage == nil) || (card.backgroundImage != nil && backgroundImage == nil) {
            contentError = String(localized: "Some card images are unavailable on this device.")
        }
        guard card.hasMemberNumber || card.barcodeFormat != nil else { return }
        do {
            secrets = try WalletStore.secrets(for: card)
            if let format = card.barcodeFormat {
                barcodeImage = try BarcodeRenderer.image(payload: secrets.barcodePayload, format: format)
            }
        } catch {
            contentError = error.localizedDescription
        }
    }

    func hide() {
        isRevealed = false
        authenticationNeeded = false
        barcodeImage = nil
        frontImage = nil
        backImage = nil
        logoImage = nil
        backgroundImage = nil
        contentError = nil
        secrets = CardSecrets()
    }

    func rows(for card: WalletCard, query: String) -> [CardDetailRow] {
        var rows: [CardDetailRow] = [
            .init(id: "type", label: "Card Type", localizedValue: card.type.label)
        ]
        if let category = card.categoryName, !category.isEmpty {
            rows.append(.init(id: "category", label: "Category", value: category))
        }
        rows.append(contentsOf: CardField.allCases.compactMap { row(for: $0, card: card) })
        if let format = card.barcodeFormat {
            rows.append(.init(id: "barcodeFormat", label: "Barcode Format", localizedValue: format.label))
            if !secrets.barcodePayload.isEmpty {
                rows.append(.init(id: "barcodeValue", label: "Barcode Value", value: secrets.barcodePayload))
            }
        }
        if !card.notes.isEmpty {
            rows.append(.init(id: "notes", label: "Notes", value: card.notes))
        }
        rows.append(.init(id: "theme", label: "Color Theme", localizedValue: card.theme.label))
        rows.append(.init(id: "design", label: "Card Design", localizedValue: card.design.label))
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return rows }
        rows.insert(.init(id: "title", label: "Title", value: card.title), at: 0)
        return rows.filter { row in
            row.value.localizedStandardContains(query) ||
                String(localized: row.label).localizedStandardContains(query) ||
                row.localizedValue.map { String(localized: $0).localizedStandardContains(query) } == true
        }
    }

    private func row(for field: CardField, card: WalletCard) -> CardDetailRow? {
        let value: String
        switch field {
        case .issuer: value = card.issuer
        case .programName: value = card.programName
        case .memberName: value = card.memberName
        case .status: value = card.status
        case .expiryDate: value = card.expiryDate?.formatted(date: .abbreviated, time: .omitted) ?? ""
        case .last4: value = card.last4.isEmpty ? "" : "•••• \(card.last4)"
        case .memberNumber:
            guard card.hasMemberNumber else { return nil }
            if !isRevealed {
                return .init(id: field.id, label: field.label, localizedValue: "Locked")
            }
            if secrets.memberNumber.isEmpty {
                return .init(id: field.id, label: field.label, localizedValue: "Unavailable on this device")
            }
            value = secrets.memberNumber
        }
        guard !value.isEmpty else { return nil }
        return .init(id: field.id, label: field.label, value: value)
    }
}

private struct CardDetailRow: Identifiable {
    let id: String
    let label: LocalizedStringResource
    var value = ""
    var localizedValue: LocalizedStringResource?
}

private struct CardFlip: AnimatableModifier {
    var angle: Double
    let back: Bool

    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    func body(content: Content) -> some View {
        let visible = back ? angle < -90 : angle >= -90
        content
            .rotation3DEffect(.degrees(back ? angle + 180 : angle), axis: (x: 0, y: 1, z: 0), perspective: 0.50)
            .opacity(visible ? 1 : 0)
    }
}

private struct StoreBarcodeView: View {
    let image: UIImage
    let title: String
    let format: BarcodeFormat?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var brightnessLease: BarcodeBrightness.Lease?

    var body: some View {
        ZStack {
            Color.white.ignoresSafeArea()
            VStack(spacing: 24) {
                HStack(spacing: 10) {
                    Text(title)
                        .font(.title2.bold())
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                    Button("Close Barcode", systemImage: "xmark", action: { dismiss() })
                        .labelStyle(.iconOnly)
                        .buttonStyle(WalletGlassButtonStyle())
                        .keyboardShortcut(.cancelAction)
                }
                Spacer(minLength: 0)
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.none)
                    .scaledToFit()
                    .frame(maxWidth: 700)
                    .accessibilityLabel("Scannable barcode")
                if let format {
                    Text(format.label).font(.subheadline).foregroundStyle(.black.opacity(0.68))
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(.black)
            .padding(24)
            .frame(maxWidth: 760)
        }
        .background {
            WindowScreenReader { screen in
                guard scenePhase == .active, brightnessLease == nil else { return }
                brightnessLease = BarcodeBrightness.acquire(on: screen)
            }
            .accessibilityHidden(true)
        }
        .onDisappear(perform: restoreBrightness)
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase != .active {
                restoreBrightness()
                dismiss()
            }
        }
        .preferredColorScheme(.light)
    }

    private func restoreBrightness() {
        guard let brightnessLease else { return }
        BarcodeBrightness.release(brightnessLease)
        self.brightnessLease = nil
    }
}

private struct WindowScreenReader: UIViewRepresentable {
    let didAttach: (UIScreen) -> Void

    func makeUIView(context: Context) -> ScreenReaderView {
        let view = ScreenReaderView()
        view.didAttach = didAttach
        return view
    }

    func updateUIView(_ uiView: ScreenReaderView, context: Context) {
        uiView.didAttach = didAttach
    }

    final class ScreenReaderView: UIView {
        var didAttach: ((UIScreen) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let screen = window?.windowScene?.screen else { return }
            Task { @MainActor [weak self] in
                guard self?.window?.windowScene?.screen === screen else { return }
                self?.didAttach?(screen)
            }
        }
    }
}

@MainActor
private enum BarcodeBrightness {
    struct Lease {
        let id = UUID()
        let screenID: ObjectIdentifier
    }

    private struct Override {
        let screen: UIScreen
        let originalBrightness: CGFloat
        var leaseIDs: Set<UUID>
    }

    private static var overrides: [ObjectIdentifier: Override] = [:]

    static func acquire(on screen: UIScreen) -> Lease {
        let screenID = ObjectIdentifier(screen)
        let lease = Lease(screenID: screenID)
        if overrides[screenID] == nil {
            overrides[screenID] = Override(screen: screen, originalBrightness: screen.brightness, leaseIDs: [])
        }
        overrides[screenID]?.leaseIDs.insert(lease.id)
        screen.brightness = 1
        return lease
    }

    static func release(_ lease: Lease) {
        guard var activeOverride = overrides[lease.screenID] else { return }
        activeOverride.leaseIDs.remove(lease.id)
        if activeOverride.leaseIDs.isEmpty {
            activeOverride.screen.brightness = activeOverride.originalBrightness
            overrides.removeValue(forKey: lease.screenID)
        } else {
            overrides[lease.screenID] = activeOverride
        }
    }
}

func thumbnail(for fileName: String?) -> UIImage? {
    guard let data = ImageStore.load(fileName) else { return nil }
    return UIImage(data: data)
}
