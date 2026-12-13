import PhotosUI
import SwiftData
import SwiftUI

/// Form for a new or existing card, with a live preview. Photos added to it are cropped and read automatically.
struct CardFormView: View {
    enum Side { case front, back }

    /// A photo that hasn't been cropped and read yet.
    struct NewPhoto {
        enum Source { case scan(UIImage), library(Data) }
        let side: Side
        let source: Source
    }

    private enum Field: Hashable { case name, number, holder, expiry, secondary, barcode, notes }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Category.name) private var categories: [Category]

    private let existingCard: CardItem?
    private let startingPhotos: [NewPhoto]
    private let original: CardDraft

    @State private var draft: CardDraft
    @State private var hasStarted = false
    @FocusState private var focus: Field?

    // Photos
    @State private var photoSide: Side = .front
    @State private var showCamera = false
    @State private var showLibrary = false
    @State private var libraryItem: PhotosPickerItem?
    @State private var uncropped: [Side: Data] = [:]
    @State private var photosInProgress = 0
    @State private var scanNote: String?

    @State private var errorMessage: String?
    @State private var showDiscardConfirmation = false

    init(existingCard: CardItem? = nil, photos: [NewPhoto] = []) {
        self.existingCard = existingCard
        startingPhotos = photos
        original = existingCard.map(CardDraft.init) ?? CardDraft()
        _draft = State(initialValue: original)
    }

    private var config: CardTypeConfig { CardTypeConfig.config(for: draft.type) }
    private var isPaymentCard: Bool { draft.type == .creditDebit }
    private var hasChanges: Bool { draft != original }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    preview
                    scanStatus

                    fieldSection("Photos") {
                        HStack(spacing: 12) {
                            photoTile(.front)
                            photoTile(.back)
                        }
                    }

                    fieldSection("Card Type") {
                        Picker("Type", selection: $draft.type) {
                            ForEach(CardType.allCases) { type in
                                Label(type.displayName, systemImage: type.iconName).tag(type)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(.white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    details
                    barcodeSection

                    if draft.frontPhoto == nil || draft.backPhoto == nil {
                        fieldSection("Color") {
                            CardColorPicker(selectedHex: $draft.colorHex)
                        }
                    }

                    if !categories.isEmpty {
                        fieldSection("Category") {
                            Picker("Category", selection: $draft.category) {
                                Text("None").tag(Optional<Category>.none)
                                ForEach(categories) { category in
                                    Label(category.name, systemImage: category.iconName).tag(Optional(category))
                                }
                            }
                            .tint(.white)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }

                    fieldSection("Notes") {
                        TextField("Personal notes, PIN, or reminders…", text: $draft.notes, axis: .vertical)
                            .focused($focus, equals: .notes)
                            .lineLimit(3...6)
                            .foregroundStyle(.white)
                            .padding(12)
                            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .padding(.bottom, 40)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color(red: 0.06, green: 0.06, blue: 0.12).ignoresSafeArea())
            .navigationTitle(existingCard == nil ? "New Card" : "Edit Card")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar { toolbar }
            .interactiveDismissDisabled(hasChanges)
            .cardCamera(isPresented: $showCamera) { pages in
                // Scanning two pages from the front tile fills both sides
                let sides: [Side] = photoSide == .front ? [.front, .back] : [.back]
                for (side, page) in zip(sides, pages) { add(NewPhoto(side: side, source: .scan(page))) }
            }
            .photosPicker(isPresented: $showLibrary, selection: $libraryItem, matching: .images)
            .onChange(of: libraryItem) { _, item in
                guard let item else { return }
                libraryItem = nil
                loadFromLibrary(item, side: photoSide)
            }
            .alert("Something Went Wrong", isPresented: Binding(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
            .onAppear {
                guard !hasStarted else { return }
                hasStarted = true
                startingPhotos.forEach(add)
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Cancel") {
                if hasChanges { showDiscardConfirmation = true } else { dismiss() }
            }
            .foregroundStyle(.white.opacity(0.7))
            .confirmationDialog("Discard changes?", isPresented: $showDiscardConfirmation, titleVisibility: .visible) {
                Button("Discard Changes", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
        }
        ToolbarItem(placement: .confirmationAction) {
            Button("Save", action: save)
                .fontWeight(.semibold)
                .tint(Color(hex: "#818CF8"))
                .disabled(!hasChanges || photosInProgress > 0)
        }
        // Number pads have no return key
        ToolbarItemGroup(placement: .keyboard) {
            Spacer()
            if let next = nextField {
                Button("Next") { focus = next }
            }
            Button("Done") { focus = nil }
                .fontWeight(.semibold)
        }
    }

    private var nextField: Field? {
        let order: [Field] = [.name, .number, .holder, .expiry, .secondary]
        guard let focus, let index = order.firstIndex(of: focus), index + 1 < order.count else { return nil }
        return order[index + 1]
    }

    // MARK: - Sections

    private var preview: some View {
        CardVisualView(
            type: draft.type,
            displayName: draft.name,
            cardNumber: draft.number,
            cardholderName: draft.holder,
            expiryDate: draft.expiry,
            secondaryField: draft.secondary,
            colorHex: draft.colorHex,
            frontImageData: draft.frontPhoto,
            categoryColor: draft.category?.color,
            showsPlaceholders: true
        )
        .frame(maxWidth: 420)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Card preview")
    }

    @ViewBuilder
    private var scanStatus: some View {
        if photosInProgress > 0 {
            HStack(spacing: 10) {
                ProgressView().tint(.white)
                Text("Working on the photo…")
            }
            .font(.subheadline)
            .foregroundStyle(.white.opacity(0.8))
        } else if let scanNote {
            Label(scanNote, systemImage: "text.viewfinder")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.8))
        }
    }

    private var details: some View {
        fieldSection("Details") {
            formField(config.displayNameLabel, text: $draft.name, placeholder: config.displayNamePlaceholder, field: .name)
                .textInputAutocapitalization(.words)

            formField(config.numberLabel, text: $draft.number, placeholder: config.numberPlaceholder, field: .number)
                .keyboardType(config.numberKeyboard)
                .textContentType(isPaymentCard ? .creditCardNumber : nil)
                .textInputAutocapitalization(.characters)
                .onChange(of: draft.number) { _, number in
                    let formatted = CardTypeConfig.formatNumber(number, for: draft.type)
                    if formatted != number { draft.number = formatted }
                }

            if draft.numberLooksWrong {
                Label("Check this number, a digit may be wrong", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            formField(config.holderLabel, text: $draft.holder, placeholder: config.holderPlaceholder, field: .holder)
                .textContentType(isPaymentCard ? .creditCardName : .name)
                .textInputAutocapitalization(.words)

            HStack(alignment: .bottom, spacing: 12) {
                formField(config.expiryLabel, text: $draft.expiry, placeholder: config.expiryPlaceholder, field: .expiry)
                    .keyboardType(isPaymentCard ? .numberPad : .numbersAndPunctuation)
                    .textContentType(isPaymentCard ? .creditCardExpiration : nil)
                    .onChange(of: draft.expiry) { _, expiry in
                        guard isPaymentCard else { return }
                        let formatted = CardTypeConfig.formatExpiry(expiry)
                        if formatted != expiry { draft.expiry = formatted }
                    }

                formField(config.secondaryLabel, text: $draft.secondary, placeholder: config.secondaryPlaceholder, field: .secondary)
                    .keyboardType(config.secondaryKeyboard)
                    .textContentType(isPaymentCard ? .creditCardSecurityCode : nil)
            }
        }
    }

    private var barcodeSection: some View {
        fieldSection("Barcode or QR Code") {
            Toggle("This card has a code", isOn: $draft.hasBarcode.animation())
                .tint(Color(hex: "#4F46E5"))
                .foregroundStyle(.white)

            if draft.hasBarcode {
                Picker("Format", selection: $draft.barcodeFormat) {
                    ForEach(BarcodeFormat.allCases) { format in
                        Text(format.displayName).tag(format)
                    }
                }
                .tint(.white)
                .frame(maxWidth: .infinity, alignment: .leading)

                formField("Code contents", text: $draft.barcodeData, placeholder: "Filled in when you scan the card", field: .barcode)
                    .textInputAutocapitalization(.never)

                if !draft.barcodeData.isEmpty,
                   !BarcodeGenerator.canGenerate(from: draft.barcodeData, format: draft.barcodeFormat) {
                    Label("These contents don't fit this format", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    // MARK: - Form Components

    private func fieldSection(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white.opacity(0.6))

            VStack(spacing: 12) {
                content()
            }
            .padding(16)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private func formField(_ label: String, text: Binding<String>, placeholder: String, field: Field) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.6))

            TextField(placeholder, text: text)
                .focused($focus, equals: field)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .accessibilityLabel(label)
                .foregroundStyle(.white)
                .padding(11)
                .background {
                    // The whole box is tappable. Behind the text, so it never takes taps that move the cursor
                    RoundedRectangle(cornerRadius: 10)
                        .fill(.white.opacity(0.07))
                        .contentShape(Rectangle())
                        .onTapGesture { focus = field }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(.white.opacity(focus == field ? 0.5 : 0.12), lineWidth: 1)
                        .allowsHitTesting(false)
                )
        }
    }

    private func photoTile(_ side: Side) -> some View {
        let photo = side == .front ? draft.frontPhoto : draft.backPhoto
        let label = side == .front ? "Front" : "Back"

        return Menu {
            Button("Scan with Camera", systemImage: "camera") { photoSide = side; showCamera = true }
            Button("Choose a Photo", systemImage: "photo") { photoSide = side; showLibrary = true }
            if let full = uncropped[side] {
                Button("Use Uncropped Photo", systemImage: "crop") {
                    uncropped[side] = nil
                    setPhoto(full, side: side)
                }
            }
            if let photo {
                Button("Rotate", systemImage: "rotate.right") { rotate(photo, side: side) }
                Button("Remove Photo", systemImage: "trash", role: .destructive) {
                    uncropped[side] = nil
                    setPhoto(nil, side: side)
                }
            }
        } label: {
            VStack(spacing: 6) {
                Color.white.opacity(0.06)
                    .aspectRatio(CardPhoto.cardAspect, contentMode: .fit)
                    .overlay {
                        if let photo {
                            StoredPhoto(data: photo) { image in
                                if let image { CardPhotoView(image: image) } else { Color.clear }
                            }
                        } else {
                            Image(systemName: "photo.badge.plus")
                                .font(.title2)
                                .foregroundStyle(.white.opacity(0.5))
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                Text(photo == nil ? "Add \(label)" : label)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .accessibilityLabel(photo == nil ? "Add \(label.lowercased()) photo" : "\(label) photo, change")
    }

    // MARK: - Photos

    private func loadFromLibrary(_ item: PhotosPickerItem, side: Side) {
        photosInProgress += 1
        Task {
            defer { photosInProgress -= 1 }
            if let data = try? await item.loadTransferable(type: Data.self) {
                add(NewPhoto(side: side, source: .library(data)))
            } else {
                errorMessage = "The photo couldn't be loaded. If it is stored in iCloud, check your connection and try again."
            }
        }
    }

    /// Crops a photo, reads it and fills in the empty fields.
    private func add(_ photo: NewPhoto) {
        photosInProgress += 1
        Task {
            defer { photosInProgress -= 1 }
            var result: OCRService.Result?
            switch photo.source {
            case .scan(let image):
                if let decoded = await Task.detached(operation: { CardPhoto.downsampled(image) }).value {
                    result = await OCRService.process(decoded, findsCard: false, readsText: photo.side == .front)
                }
            case .library(let data):
                if let decoded = await Task.detached(operation: { CardPhoto.downsampled(data) }).value {
                    result = await OCRService.process(decoded, findsCard: true, readsText: photo.side == .front)
                }
            }
            guard let result else {
                errorMessage = "The photo couldn't be read. Try another one."
                return
            }

            withAnimation {
                setPhoto(result.photo, side: photo.side)
                uncropped[photo.side] = result.uncropped
                let before = draft
                draft.fill(from: result.fields)
                if draft != before {
                    scanNote = "Filled in from your photo. Please check it."
                } else if photo.side == .front, result.fields.isEmpty, scanNote == nil {
                    scanNote = "No details could be read. Type them in below."
                }
            }
        }
    }

    private func rotate(_ photo: Data, side: Side) {
        photosInProgress += 1
        Task {
            defer { photosInProgress -= 1 }
            let turned = await Task.detached {
                CardPhoto.downsampled(photo).flatMap { CardPhoto.rotated($0, .right) }.flatMap(CardPhoto.encoded)
            }.value
            if let turned { setPhoto(turned, side: side) }
        }
    }

    private func setPhoto(_ data: Data?, side: Side) {
        switch side {
        case .front: draft.frontPhoto = data
        case .back:  draft.backPhoto = data
        }
    }

    // MARK: - Save

    private func save() {
        let card = existingCard ?? CardItem()
        draft.write(to: card)
        if existingCard == nil {
            // New cards go on top
            let first = try? modelContext.fetch(FetchDescriptor<CardItem>(sortBy: [SortDescriptor(\.sortIndex)])).first
            card.sortIndex = (first?.sortIndex ?? 1) - 1
            modelContext.insert(card)
        }
        do {
            try modelContext.save()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            dismiss()
        } catch {
            // Otherwise the changes would be saved later, even after Cancel
            modelContext.rollback()
            errorMessage = "The card couldn't be saved. \(error.localizedDescription)"
        }
    }
}
