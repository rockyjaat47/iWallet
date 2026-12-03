import AVFoundation
import PhotosUI
import SwiftData
import SwiftUI
import UIKit
import VisionKit

@MainActor
struct AddCardView: View {
    private typealias ImagePurpose = AddCardViewModel.ImagePurpose

    private enum CameraRoute: Identifiable {
        case barcode, photo(ImagePurpose), document

        var id: String {
            switch self {
            case .barcode: "barcode"
            case .photo: "photo"
            case .document: "document"
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @Query private var savedCards: [WalletCard]
    @State private var model = AddCardViewModel()
    @State private var editing = false
    @State private var didLoad = false
    @State private var photoItem: PhotosPickerItem?
    @State private var photoPurpose: ImagePurpose = .importCard
    @State private var pickingPhoto = false
    @State private var loadingPhoto = false
    @State private var camera: CameraRoute?
    @State private var nfcReader = CardNFCReader()
    @State private var nfcSelection: NFCImportSelection?
    @State private var readingNFC = false
    @State private var errorMessage: String?
    @State private var canOpenSettings = false
    @State private var requestingCamera = false
    @State private var showingCategoryEntry = false
    @State private var categoryEntry = ""

    private let card: WalletCard?
    private let onSaved: (WalletCard) -> Void

    init(card: WalletCard? = nil, onSaved: @escaping (WalletCard) -> Void = { _ in }) {
        self.card = card
        self.onSaved = onSaved
    }

    var body: some View {
        NavigationStack {
            ZStack {
                WalletBackdrop()
                if editing {
                    editor
                } else if card == nil {
                    sourceList
                } else {
                    ProgressView("Opening card…")
                }
            }
            .disabled(model.isBusy || loadingPhoto || requestingCamera || readingNFC)
            .overlay {
                if model.isBusy || loadingPhoto {
                    ProgressView("Reading card…")
                        .padding(20)
                        .modifier(WalletGlassSurface(shape: RoundedRectangle(cornerRadius: 20)))
                }
            }
            .navigationTitle(card == nil ? "Add Card" : "Edit Card")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier(editing ? "add.customizer.cancel" : "add.source.cancel")
                }
                if editing {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save", action: save)
                            .disabled(!canSave)
                            .accessibilityIdentifier("add.customizer.save")
                    }
                }
            }
        }
        .task {
            guard !didLoad else { return }
            didLoad = true
            if let card {
                do {
                    try model.load(card)
                    editing = true
                } catch {
                    show(error)
                }
            }
        }
        .photosPicker(isPresented: $pickingPhoto, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            let purpose = photoPurpose
            loadingPhoto = true
            Task {
                defer {
                    photoItem = nil
                    loadingPhoto = false
                }
                do {
                    guard let data = try await item.loadTransferable(type: Data.self) else {
                        throw CardCaptureError.unreadableImage
                    }
                    await applyImages([data], purpose: purpose)
                } catch {
                    show(error)
                }
            }
        }
        .fullScreenCover(item: $camera) { route in
            switch route {
            case .barcode:
                LiveBarcodeCapture { result in
                    camera = nil
                    switch result {
                    case let .success(value):
                        model.apply(value)
                        editing = true
                    case let .failure(error): show(error)
                    case nil: break
                    }
                }
            case let .photo(purpose):
                CardPhotoCamera { result in
                    camera = nil
                    let images = result.map { $0.map { [$0] } }
                    finishPhotography(images, purpose: purpose)
                }
                .ignoresSafeArea()
            case .document:
                CardDocumentCamera { result in
                    camera = nil
                    finishPhotography(result, purpose: .importCard)
                }
                .ignoresSafeArea()
            }
        }
        .sheet(item: $nfcSelection) { selection in
            NFCImportReviewView(selection: selection) { notes in
                model.applyNFCNotes(notes)
                editing = true
            }
        }
        .onDisappear(perform: stopNFCScan)
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                stopNFCScan()
                nfcSelection = nil
            }
        }
        .alert("iWallet", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            if canOpenSettings {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .alert("New Category", isPresented: $showingCategoryEntry) {
            TextField("Name", text: $categoryEntry)
                .textInputAutocapitalization(.words)
                .accessibilityIdentifier("add.category.name")
            Button("Cancel", role: .cancel) {}
            Button("Use Category", action: applyCategory)
                .accessibilityIdentifier("add.category.use")
        }
    }

    private var canSave: Bool {
        let hasTitle = !model.draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasRequiredImage = !model.isImageOnly || model.draft.frontImage != nil
        return hasTitle && hasRequiredImage && !model.isBusy && !loadingPhoto && !requestingCamera
    }

    private var sourceList: some View {
        GeometryReader { geometry in
            ScrollView {
                let columnCount = geometry.size.width >= 650 && !dynamicTypeSize.isAccessibilitySize ? 2 : 1
                VStack(alignment: .leading, spacing: 16) {
                    Text("How would you like to add your card?")
                        .font(.title3.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columnCount), spacing: 10) {
                        source("Scan Barcode or QR", subtitle: "Use the camera to read a code", icon: "barcode.viewfinder", id: "add.source.live") {
                            openCamera(.barcode)
                        }
                        source("Import from Photo", subtitle: "Find a barcode and card details in a photo", icon: "photo.on.rectangle.angled", id: "add.source.photo") {
                            pickPhoto(.importCard)
                        }
                        source("Take a Photo", subtitle: "Capture a card and read its details", icon: "camera", id: "add.source.camera") {
                            openCamera(.photo(.importCard))
                        }
                        source("Scan Physical Card", subtitle: "Crop the front and back with the document camera", icon: "doc.viewfinder", id: "add.source.document") {
                            openCamera(.document)
                        }
                        source("Manual Entry", subtitle: "Enter the details and choose a barcode format", icon: "keyboard", id: "add.source.manual") {
                            editing = true
                        }
                        source("Image Card", subtitle: "Use a photo as the card face", icon: "photo", id: "add.source.image") {
                            pickPhoto(.imageOnly)
                        }
                        source("Scan NFC Tag", subtitle: NFCImportAvailability.current.detail, icon: "wave.3.right", id: "add.source.nfc") {
                            scanNFCTag()
                        }
                    }
                    Text("Use Manual Entry and the last four digits for payment cards. For document scans, capture the front first.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: 800)
                .padding(20)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func source(_ label: LocalizedStringResource, subtitle: LocalizedStringResource, icon: String, id: String,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.tint)
                    .frame(width: 42, height: 42)
                    .background(Color.accentColor.opacity(0.13), in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(label).font(.body.weight(.medium)).foregroundStyle(.primary)
                    Text(subtitle).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
            .modifier(WalletGlassSurface(shape: RoundedRectangle(cornerRadius: 19), interactive: true))
            .contentShape(RoundedRectangle(cornerRadius: 19))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private var editor: some View {
        GeometryReader { geometry in
            if geometry.size.width >= 720, !dynamicTypeSize.isAccessibilitySize {
                HStack(alignment: .top, spacing: 0) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Preview")
                                .font(.headline)
                                .accessibilityAddTraits(.isHeader)
                            previewCard
                            if let notice = model.notice { importNotice(notice) }
                        }
                        .padding(.horizontal, 24)
                        .padding(.vertical, 26)
                    }
                    .frame(width: min(455, geometry.size.width * 0.43))
                    editorForm(includesPreview: false)
                }
            } else {
                editorForm(includesPreview: true)
            }
        }
    }

    private var previewCard: some View {
        WalletCardFace(
            title: model.draft.title.isEmpty ? String(localized: "Card Title") : model.draft.title,
            issuer: model.draft.displayFields.contains(.issuer) ? model.draft.issuer : "",
            type: model.draft.type,
            theme: model.draft.theme,
            logo: model.draft.logoImage.flatMap { UIImage(data: $0) },
            image: model.draft.frontImage.flatMap { UIImage(data: $0) },
            last4: model.draft.type == .payment && model.draft.displayFields.contains(.last4) ? model.draft.last4 : nil,
            isFavorite: model.draft.isFavorite,
            categoryTitle: model.draft.categoryName,
            design: model.draft.design,
            backgroundImage: model.draft.backgroundImage.flatMap { UIImage(data: $0) }
        )
        .aspectRatio(1.65, contentMode: .fit)
        .frame(maxWidth: 460)
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    private func importNotice(_ notice: String) -> some View {
        Label(notice, systemImage: "info.circle")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    private func editorForm(includesPreview: Bool) -> some View {
        @Bindable var model = model
        return Form {
            if includesPreview {
                Section("Preview") {
                    previewCard
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                        .listRowBackground(Color.clear)
                    if let notice = model.notice { importNotice(notice) }
                }
            }

            Section("Card") {
                TextField("Title", text: $model.draft.title)
                    .accessibilityIdentifier("add.customizer.title")
                TextField("Issuer", text: $model.draft.issuer)
                Picker("Type", selection: $model.draft.type) {
                    ForEach(CardType.allCases, id: \.self) { type in Text(type.label).tag(type) }
                }
                .accessibilityIdentifier("add.customizer.type")
                .onChange(of: model.draft.type) { _, type in
                    if type == .payment { model.clearForPayment() }
                }
                categoryPicker
                Toggle("Favorite", isOn: $model.draft.isFavorite)
            }

            appearanceSection

            Section {
                TextField("Program Name", text: $model.draft.programName)
                TextField("Member Name", text: $model.draft.memberName)
                    .textContentType(.name)
                if model.draft.type != .payment {
                    TextField("Member Number", text: $model.draft.memberNumber)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("add.customizer.number")
                        .onChange(of: model.draft.memberNumber) { previous, number in
                            if model.draft.barcodeFormat != nil && (model.draft.barcodePayload.isEmpty || model.draft.barcodePayload == previous) {
                                model.draft.barcodePayload = number
                            }
                        }
                } else {
                    TextField("Last Four Digits", text: $model.draft.last4)
                        .keyboardType(.numberPad)
                        .accessibilityIdentifier("add.customizer.last4")
                }
                TextField("Status", text: $model.draft.status)
                Toggle("Has Expiry Date", isOn: Binding(get: { model.draft.expiryDate != nil }, set: { enabled in
                    model.draft.expiryDate = enabled ? Date() : nil
                }))
                if model.draft.expiryDate != nil {
                    DatePicker("Expiry Date", selection: Binding(get: { model.draft.expiryDate ?? Date() }, set: { model.draft.expiryDate = $0 }), displayedComponents: .date)
                }
            } header: {
                Text("Details")
            } footer: {
                if model.draft.type == .payment {
                    Text("Payment cards are for reference. Enter only the last four digits and keep the full number and security code private.")
                }
            }

            if model.draft.type != .payment {
                if !model.isImageOnly {
                    Section("Barcode") {
                        Picker("Format", selection: $model.draft.barcodeFormat) {
                            Text("None").tag(nil as BarcodeFormat?)
                            ForEach(BarcodeFormat.allCases, id: \.self) { format in
                                Text(format.label).tag(Optional(format))
                            }
                        }
                        .accessibilityIdentifier("add.customizer.format")
                        .onChange(of: model.draft.barcodeFormat) { _, format in
                            if format == nil {
                                model.draft.barcodePayload = ""
                            } else if model.draft.barcodePayload.isEmpty {
                                model.draft.barcodePayload = model.draft.memberNumber
                            }
                        }
                        if model.draft.barcodeFormat != nil {
                            TextField("Barcode Value", text: $model.draft.barcodePayload)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .accessibilityIdentifier("add.customizer.barcodePayload")
                        }
                    }
                }
                Section("Images") {
                    imageRow("Front Image", data: model.draft.frontImage, purpose: model.isImageOnly ? .imageOnly : .front) { model.draft.frontImage = nil }
                    imageRow("Back Image", data: model.draft.backImage, purpose: .back) { model.draft.backImage = nil }
                    imageRow("Logo", data: model.draft.logoImage, purpose: .logo) { model.draft.logoImage = nil }
                }
            }

            Section("Fields to Display") {
                ForEach(CardField.allCases.filter { model.draft.type == .payment ? $0 != .memberNumber : $0 != .last4 }, id: \.self) { field in
                    Toggle(isOn: Binding(get: { model.draft.displayFields.contains(field) }, set: { visible in
                        if visible { model.draft.displayFields.append(field) }
                        else { model.draft.displayFields.removeAll { $0 == field } }
                    })) {
                        Text(field.label)
                    }
                }
            }

            Section("Notes") {
                TextField("Notes", text: $model.draft.notes, axis: .vertical)
                    .lineLimit(2...6)
            }
        }
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
    }

    private var appearanceSection: some View {
        @Bindable var model = model
        return Section {
            Picker("Color Theme", selection: $model.draft.theme) {
                ForEach(CardTheme.allCases, id: \.self) { theme in
                    Label {
                        Text(theme.label)
                    } icon: {
                        Circle().fill(LinearGradient(colors: theme.colors, startPoint: .bottomLeading, endPoint: .topTrailing))
                            .frame(width: 18, height: 18)
                    }
                    .tag(theme)
                }
            }
            designPicker
            if model.draft.type != .payment {
                imageRow("Background Image", data: model.draft.backgroundImage, purpose: .background) {
                    model.draft.backgroundImage = nil
                }
                .accessibilityIdentifier("add.customizer.background")
            }
        } header: {
            Text("Appearance")
        } footer: {
            if model.draft.type != .payment {
                Text("Background art appears on the outside face. Add photos of the physical card in Images.")
            }
        }
    }

    private var designPicker: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: dynamicTypeSize.isAccessibilitySize ? 1 : 2)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Card Design")
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(CardDesign.allCases, id: \.self) { design in
                    designOption(design)
                }
            }
        }
        .padding(.vertical, 5)
    }

    private func designOption(_ design: CardDesign) -> some View {
        let selected = model.draft.design == design
        return Button {
            model.draft.design = design
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                WalletCardFace(
                    title: String(localized: "Card Title"),
                    issuer: "",
                    type: model.draft.type,
                    theme: model.draft.theme,
                    design: design
                )
                .aspectRatio(1.65, contentMode: .fit)
                .accessibilityHidden(true)
                HStack(spacing: 4) {
                    Text(design.label)
                        .font(.subheadline.weight(.medium))
                    Spacer(minLength: 0)
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.tint)
                            .accessibilityHidden(true)
                    }
                }
            }
            .padding(7)
            .modifier(WalletGlassSurface(shape: RoundedRectangle(cornerRadius: 15), interactive: true))
            .overlay {
                RoundedRectangle(cornerRadius: 15)
                    .strokeBorder(Color.accentColor.opacity(selected ? 0.85 : 0), lineWidth: 2)
                    .allowsHitTesting(false)
            }
            .contentShape(RoundedRectangle(cornerRadius: 15))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(design.label))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("add.design.\(design.rawValue)")
    }

    private var categoryPicker: some View {
        LabeledContent("Category") {
            Menu {
                Button {
                    model.draft.categoryName = nil
                } label: {
                    if model.draft.categoryName == nil {
                        Label("Uncategorized", systemImage: "checkmark")
                    } else {
                        Text("Uncategorized")
                    }
                }
                ForEach(availableCategories, id: \.self) { category in
                    Button {
                        model.draft.categoryName = category
                    } label: {
                        if let current = model.draft.categoryName, matchesCategory(current, category) {
                            Label(category, systemImage: "checkmark")
                        } else {
                            Text(category)
                        }
                    }
                }
                Button("New Category", systemImage: "plus") {
                    categoryEntry = ""
                    showingCategoryEntry = true
                }
                .accessibilityIdentifier("add.category.create")
            } label: {
                HStack(spacing: 5) {
                    if let category = model.draft.categoryName {
                        Text(category)
                    } else {
                        Text("Uncategorized")
                    }
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption.weight(.medium))
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
            }
            .accessibilityIdentifier("add.customizer.category")
            .accessibilityLabel("Category")
            .accessibilityValue(model.draft.categoryName ?? String(localized: "Uncategorized"))
        }
    }

    private var availableCategories: [String] {
        let sortedNames = Set(savedCards.compactMap(\.categoryName)).sorted {
            $0.localizedStandardCompare($1) == .orderedAscending
        }
        return sortedNames.reduce(into: []) { categories, name in
            if !categories.contains(where: { matchesCategory($0, name) }) { categories.append(name) }
        }
    }

    private func applyCategory() {
        let name = categoryEntry.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !name.isEmpty else { return }
        model.draft.categoryName = availableCategories.first { matchesCategory($0, name) } ?? name
    }

    private func matchesCategory(_ first: String, _ second: String) -> Bool {
        first.compare(second, options: [.caseInsensitive, .diacriticInsensitive], locale: .current) == .orderedSame
    }

    private func imageRow(_ title: LocalizedStringKey, data: Data?, purpose: ImagePurpose, remove: @escaping () -> Void) -> some View {
        Menu {
            Button("Choose Photo", systemImage: "photo") { pickPhoto(purpose) }
            if purpose != .logo && purpose != .background {
                Button("Take Photo", systemImage: "camera") { openCamera(.photo(purpose)) }
            }
            if data != nil {
                Button("Remove Image", systemImage: "trash", role: .destructive, action: remove)
            }
        } label: {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer()
                if let data, let image = UIImage(data: data) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 50, height: 34)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                        .accessibilityLabel("Image selected")
                } else {
                    Image(systemName: "plus.circle").accessibilityLabel("Add image")
                }
            }
            .frame(minHeight: 44)
        }
    }

    private func pickPhoto(_ purpose: ImagePurpose) {
        photoPurpose = purpose
        pickingPhoto = true
    }

    private func scanNFCTag() {
        readingNFC = true
        nfcReader.scan { result in
            readingNFC = false
            switch result {
            case let .success(records): nfcSelection = NFCImportSelection(records: records)
            case let .failure(error): show(error)
            case nil: break
            }
        }
    }

    private func stopNFCScan() {
        nfcReader.cancel()
        readingNFC = false
    }

    private func openCamera(_ route: CameraRoute) {
        requestingCamera = true
        Task {
            defer { requestingCamera = false }
            if case .document = route, !VNDocumentCameraViewController.isSupported {
                show(CardCaptureError.scannerUnavailable)
                return
            }
            if case .photo = route, !UIImagePickerController.isSourceTypeAvailable(.camera) {
                show(CardCaptureError.cameraUnavailable)
                return
            }
            guard AVCaptureDevice.default(for: .video) != nil else {
                show(CardCaptureError.cameraUnavailable)
                return
            }
            let permitted: Bool
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized: permitted = true
            case .notDetermined: permitted = await AVCaptureDevice.requestAccess(for: .video)
            case .denied, .restricted: permitted = false
            @unknown default: permitted = false
            }
            if permitted { camera = route }
            else { show(CardCaptureError.cameraPermission, settings: true) }
        }
    }

    private func finishPhotography(_ result: Result<[Data], Error>?, purpose: ImagePurpose) {
        switch result {
        case let .success(images): Task { await applyImages(images, purpose: purpose) }
        case let .failure(error): show(error)
        case nil: break
        }
    }

    private func applyImages(_ images: [Data], purpose: ImagePurpose) async {
        do {
            try await model.importImages(images, first: purpose)
            editing = true
        } catch {
            show(error)
        }
    }

    private func save() {
        do {
            let saved = try model.save(editing: card, in: context)
            onSaved(saved)
            dismiss()
        } catch {
            show(error)
        }
    }

    private func show(_ error: Error, settings: Bool = false) {
        canOpenSettings = settings
        errorMessage = error.localizedDescription
    }
}
