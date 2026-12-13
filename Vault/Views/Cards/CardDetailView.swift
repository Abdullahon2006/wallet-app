import SwiftUI
import SwiftData

/// Detail view for a single card, with 3D flip at the top and editable metadata below.
struct CardDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let card: CardItem
    /// Called when the user confirms deletion; the owner deletes the card after this screen closes.
    let onDelete: () -> Void

    @State private var isShowingBack: Bool = false
    @State private var isEditing: Bool = false
    @State private var showDeleteConfirmation: Bool = false
    @State private var showBarcodeDisplay: Bool = false
    @State private var copiedLabel: String?
    @State private var isCardRevealed: Bool = false
    @State private var revealedLabels: Set<String> = []
    @State private var lockManager = LockManager.shared

    var body: some View {
        NavigationStack {
            ZStack {
                Color(red: 0.06, green: 0.06, blue: 0.12)
                    .ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 24) {
                        FlipCardView(isShowingBack: $isShowingBack) {
                            CardRowView(card: card, isRevealed: isCardRevealed)
                        } back: {
                            CardBackView(card: card, isSensitive: lockManager.isSensitiveModeEnabled && !isCardRevealed)
                        }
                        .frame(maxWidth: 420)
                        .padding(.horizontal, 20)

                        Label("Drag or tap to flip", systemImage: "hand.draw.fill")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.5))

                        // Quick actions
                        HStack(spacing: 16) {
                            if card.barcodeData != nil, card.barcodeFormat != nil {
                                quickActionButton(icon: "barcode", label: "Barcode") {
                                    showBarcodeDisplay = true
                                }
                            }

                            quickActionButton(icon: "arrow.triangle.2.circlepath", label: "Flip") {
                                isShowingBack.toggle()
                            }

                            if lockManager.isSensitiveModeEnabled {
                                quickActionButton(
                                    icon: isCardRevealed ? "eye.slash" : "eye", label: isCardRevealed ? "Hide" : "Show"
                                ) {
                                    withAnimation { isCardRevealed.toggle() }
                                    revealedLabels = []
                                }
                            }

                            quickActionButton(icon: "square.and.pencil", label: "Edit") {
                                isEditing = true
                            }
                        }
                        .padding(.horizontal, 20)

                        // Card details
                        let config = CardTypeConfig.config(for: card.cardType)

                        VStack(spacing: 0) {
                            if let number = card.formattedNumber {
                                detailRow(config.numberLabel, number, copies: card.copyableNumber, isPrivate: true)
                            }
                            detailRow(config.holderLabel, card.cardholderName)
                            detailRow(config.expiryLabel, card.expiryDate, isPrivate: true)
                            detailRow(config.secondaryLabel, card.secondaryField, isPrivate: card.cardType.isSecondaryFieldSensitive)
                            detailRow("Notes", card.notes, isPrivate: true)
                            infoRow("Type", card.cardType.displayName)
                            if let category = card.category {
                                infoRow("Category", category.name)
                            }
                            infoRow("Added", card.createdAt.formatted(date: .abbreviated, time: .shortened), isLast: true)
                        }
                        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
                        .padding(.horizontal, 20)

                        // Delete button
                        Button(role: .destructive) {
                            showDeleteConfirmation = true
                        } label: {
                            Label("Delete Card", systemImage: "trash")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.red)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 40)
                    }
                    .padding(.top, 16)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle(card.displayName.isEmpty ? card.cardType.displayName : card.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
            .sheet(isPresented: $isEditing) {
                CardFormView(existingCard: card)
            }
            .sheet(isPresented: $showBarcodeDisplay) {
                if let barcodeData = card.barcodeData, let format = card.barcodeFormat {
                    BarcodeDisplayView(data: barcodeData, format: format, cardName: card.displayName)
                }
            }
            .onChange(of: lockManager.isLocked) {
                // This screen stays open under the lock screen
                isCardRevealed = false
                revealedLabels = []
            }
            .confirmationDialog("Delete Card", isPresented: $showDeleteConfirmation) {
                Button("Delete", role: .destructive) {
                    onDelete()
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This card will be permanently deleted.")
            }
        }
    }

    // MARK: - Components

    private func quickActionButton(icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.title3)
                    .foregroundStyle(.white)
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    /// A field the user entered. Tapping it copies the value; empty fields are left out.
    @ViewBuilder
    private func detailRow(_ label: String, _ value: String?, copies: String? = nil, isPrivate: Bool = false) -> some View {
        if let value, !value.isEmpty {
            let canHide = isPrivate && lockManager.isSensitiveModeEnabled && !isCardRevealed
            let isHidden = canHide && !revealedLabels.contains(label)
            let isCopied = copiedLabel == label

            HStack(spacing: 0) {
                Button {
                    copy(copies ?? value, label: label, isPrivate: isPrivate)
                } label: {
                    HStack(spacing: 12) {
                        rowText(label, value)
                            .blur(radius: isHidden ? 8 : 0)
                            .overlay(alignment: .topLeading) {
                                // Only the value is hidden, so its name is drawn again on top
                                if isHidden { rowText(label, " ") }
                            }
                        Spacer(minLength: 0)
                        Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                            .contentTransition(.symbolEffect(.replace))
                            .font(.subheadline)
                            .foregroundStyle(isCopied ? .green : .white.opacity(0.45))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(RowButtonStyle())
                .accessibilityLabel(isHidden ? "\(label), hidden" : "\(label), \(value)")
                .accessibilityHint("Copies it")

                if canHide {
                    Button {
                        withAnimation { revealedLabels.formSymmetricDifference([label]) }
                    } label: {
                        Image(systemName: isHidden ? "eye" : "eye.slash")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.6))
                            .frame(width: 48, height: 48)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(isHidden ? "Show \(label)" : "Hide \(label)")
                }
            }

            Divider().overlay(.white.opacity(0.1)).padding(.leading, 16)
        }
    }

    private func infoRow(_ label: String, _ value: String, isLast: Bool = false) -> some View {
        VStack(spacing: 0) {
            rowText(label, value)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            if !isLast {
                Divider().overlay(.white.opacity(0.1)).padding(.leading, 16)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func rowText(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.55))
            Text(value)
                .font(.body)
                .foregroundStyle(.white)
                .multilineTextAlignment(.leading)
        }
    }

    private func copy(_ text: String, label: String, isPrivate: Bool) {
        Clipboard.copy(text, isPrivate: isPrivate)
        AccessibilityNotification.Announcement("Copied").post()
        withAnimation { copiedLabel = label }
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            if copiedLabel == label { withAnimation { copiedLabel = nil } }
        }
    }
}

private struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background(.white.opacity(configuration.isPressed ? 0.1 : 0))
    }
}
