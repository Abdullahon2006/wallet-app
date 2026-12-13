import SwiftUI
import SwiftData

/// Display modes for viewing cards in the wallet deck.
enum DeckDisplayMode: String, CaseIterable {
    case walletStack = "Stack"
    case expandedList = "List"

    var iconName: String {
        switch self {
        case .walletStack:   return "rectangle.stack.fill"
        case .expandedList:  return "rectangle.grid.1x2.fill"
        }
    }
}

/// The wallet: a stack of overlapping cards that can be opened, rearranged, filtered and searched.
struct CardDeckView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var cards: [CardItem]
    @Query(sort: \Category.name) private var categories: [Category]

    @AppStorage("deckDisplayMode") private var displayMode: DeckDisplayMode = .walletStack
    @State private var searchText: String = ""
    @State private var selectedCategoryID: UUID?
    @State private var showAddSheet: Bool = false
    @State private var selectedCard: CardItem?
    @State private var cardToDelete: CardItem?
    @State private var barcodeCard: CardItem?
    @State private var focusedCardId: UUID?
    @State private var copiedCardId: UUID?

    // Rearranging
    @State private var draggedID: UUID?
    /// Keeps a dropped card in front until it has settled.
    @State private var frontID: UUID?
    @State private var dragY: CGFloat = 0
    @State private var grabOffset: CGFloat = 0
    /// The order while a card is being dragged, saved when it is dropped.
    @State private var dragOrder: [UUID] = []

    /// The chosen category, or `nil` if it has since been deleted.
    private var selectedCategory: Category? {
        categories.first { $0.id == selectedCategoryID }
    }

    private var filteredCards: [CardItem] {
        var result = cards.sorted(by: CardItem.deckOrder)

        if let category = selectedCategory {
            result = result.filter { $0.category?.id == category.id }
        }

        if !searchText.isEmpty {
            let digits = searchText.filter { !$0.isWhitespace }
            result = result.filter { card in
                card.displayName.localizedCaseInsensitiveContains(searchText) ||
                (card.cardholderName?.localizedCaseInsensitiveContains(searchText) ?? false) ||
                (!digits.isEmpty && card.cardNumber?.filter { !$0.isWhitespace }.localizedCaseInsensitiveContains(digits) ?? false) ||
                card.cardType.displayName.localizedCaseInsensitiveContains(searchText)
            }
        }

        return result
    }

    var body: some View {
        NavigationStack {
            ZStack {
                // Dark luxurious background
                Color(red: 0.05, green: 0.05, blue: 0.11)
                    .ignoresSafeArea()

                if cards.isEmpty {
                    emptyStateView
                } else {
                    VStack(spacing: 0) {
                        // Category filter chips
                        if !categories.isEmpty {
                            categoryChips
                                .padding(.top, 4)
                                .padding(.bottom, 12)
                        }

                        if filteredCards.isEmpty {
                            noMatchesView
                        } else {
                            cardsArea
                        }
                    }
                }
            }
            .searchable(text: $searchText, prompt: "Search cards, numbers, or tags")
            .navigationTitle("Vault")
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !cards.isEmpty {
                        Button {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                displayMode = (displayMode == .walletStack) ? .expandedList : .walletStack
                                focusedCardId = nil
                            }
                        } label: {
                            Image(systemName: displayMode.iconName)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.85))
                                .padding(7)
                                .background(.white.opacity(0.1), in: Circle())
                        }
                        .accessibilityLabel(displayMode == .walletStack ? "Show as list" : "Show as stack")
                    }
                }

                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showAddSheet = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [Color(hex: "#818CF8")!, Color(hex: "#C084FC")!],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    }
                    .accessibilityLabel("Add card")
                }
            }
            .sheet(isPresented: $showAddSheet) {
                AddCardFlowView()
            }
            // The card is deleted once its screen is gone, since that screen still reads from it
            .sheet(item: $selectedCard, onDismiss: deletePendingCard) { card in
                CardDetailView(card: card, onDelete: { cardToDelete = card })
            }
            .sheet(item: $barcodeCard) { card in
                if let data = card.barcodeData, let format = card.barcodeFormat {
                    BarcodeDisplayView(data: data, format: format, cardName: card.displayName)
                }
            }
        }
    }

    private var cardsArea: some View {
        ScrollViewReader { scroller in
            ScrollView {
                Group {
                    if displayMode == .walletStack && searchText.isEmpty {
                        walletStackView
                            .padding(.top, 12)
                    } else {
                        expandedListView
                            .padding(.top, 8)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 40)
                .frame(maxWidth: 460)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .onChange(of: focusedCardId) { _, id in
                guard let id else { return }
                // Bring the buttons under the card into view, once there is room for them
                Task {
                    try? await Task.sleep(for: .milliseconds(60))
                    withAnimation(Self.spring) { scroller.scrollTo(FocusArea(id: id)) }
                }
            }
            .onChange(of: cards.count) { old, new in
                // Show a card that was just added, which is on top
                guard new > old, let first = filteredCards.first else { return }
                withAnimation(Self.spring) {
                    focusedCardId = nil
                    scroller.scrollTo(first.id, anchor: .center)
                }
            }
        }
    }

    private var noMatchesView: some View {
        ContentUnavailableView {
            Label(searchText.isEmpty ? "No Cards in This Category" : "No Results", systemImage: "rectangle.on.rectangle.slash")
        } description: {
            Text(searchText.isEmpty ? "Edit a card to add it to this category." : "No card matches “\(searchText)”.")
        }
        .frame(maxHeight: .infinity)
    }

    private func deletePendingCard() {
        guard let card = cardToDelete else { return }
        cardToDelete = nil
        withAnimation(Self.spring) {
            focusedCardId = nil
            modelContext.delete(card)
        }
        try? modelContext.save()
    }

    // MARK: - Card Stack

    /// Identifies the opened card together with the space the bars need around it.
    private struct FocusArea: Hashable { let id: UUID }

    private static let spring = Animation.spring(response: 0.38, dampingFraction: 0.82)

    private var walletStackView: some View {
        let cardList = stackedCards

        return CardStackLayout(
            focusedIndex: cardList.firstIndex { $0.id == focusedCardId },
            dragged: cardList.firstIndex { $0.id == draggedID }.map { ($0, dragY) }
        ) {
            ForEach(Array(cardList.enumerated()), id: \.element.id) { index, card in
                let isFocused = focusedCardId == card.id
                let isDragged = draggedID == card.id

                VStack(spacing: 10) {
                    CardRowView(card: card)
                        .scaleEffect(isDragged ? 1.04 : 1)
                        .onTapGesture { handleCardTap(card: card) }
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityActions {
                            if index > 0 { Button("Move Up") { shift(card, by: -1) } }
                            if index < cardList.count - 1 { Button("Move Down") { shift(card, by: 1) } }
                        }

                    if isFocused {
                        focusedActions(card)
                            .transition(.opacity)
                    }
                }
                .background {
                    // Scrolling counts what is under the navigation and tab bars as visible, so ask for a bit more
                    if isFocused {
                        Color.clear
                            .padding(.top, -110)
                            .padding(.bottom, -100)
                            .id(FocusArea(id: card.id))
                    }
                }
                .zIndex(frontID == card.id ? 999 : Double(index))
                .id(card.id)
            }
        }
        .background {
            ReorderGesture(
                isEnabled: focusedCardId == nil && cardList.count > 1,
                onBegan: beginDrag,
                onMoved: moveDrag,
                onEnded: endDrag
            )
        }
    }

    private func focusedActions(_ card: CardItem) -> some View {
        HStack(spacing: 10) {
            actionPill("Details", icon: "info.circle.fill") { selectedCard = card }

            if let number = card.cardNumber, !number.isEmpty {
                let isCopied = copiedCardId == card.id
                actionPill(isCopied ? "Copied" : "Copy", icon: isCopied ? "checkmark" : "doc.on.doc.fill") {
                    Clipboard.copy(card.copyableNumber ?? number, isPrivate: true)
                    copiedCardId = card.id
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        if copiedCardId == card.id { copiedCardId = nil }
                    }
                }
                .accessibilityLabel(isCopied ? "Copied" : "Copy number")
            }

            if card.barcodeData != nil, card.barcodeFormat != nil {
                actionPill("Code", icon: "barcode") { barcodeCard = card }
            }

            Button {
                withAnimation(Self.spring) { focusedCardId = nil }
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(width: 36, height: 36)
                    .background(.white.opacity(0.14), in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Close")
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private func actionPill(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(minHeight: 36)
                .background(.white.opacity(0.14), in: Capsule())
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
    }

    private func handleCardTap(card: CardItem) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()

        if focusedCardId == card.id {
            // If tapped twice while focused, open card details
            selectedCard = card
        } else {
            withAnimation(Self.spring) { focusedCardId = card.id }
        }
    }

    // MARK: - Rearranging

    /// The cards in the order shown, which follows the finger during a drag.
    private var stackedCards: [CardItem] {
        guard !dragOrder.isEmpty else { return filteredCards }
        let byID = Dictionary(filteredCards.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return dragOrder.compactMap { byID[$0] }
    }

    private func beginDrag(at y: CGFloat) {
        let order = filteredCards.map(\.id)
        guard !order.isEmpty else { return }
        let index = max(0, min(order.count - 1, Int(y / CardStackLayout.peek)))
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        dragOrder = order
        dragY = CGFloat(index) * CardStackLayout.peek
        grabOffset = y - dragY
        frontID = order[index]
        withAnimation(Self.spring) { draggedID = order[index] }
    }

    private func moveDrag(to y: CGFloat) {
        guard let draggedID else { return }
        dragY = y - grabOffset
        let slot = max(0, min(dragOrder.count - 1, Int((dragY / CardStackLayout.peek).rounded())))
        guard dragOrder[slot] != draggedID else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(Self.spring) { dragOrder.move(draggedID, toPlaceOf: dragOrder[slot]) }
    }

    private func endDrag() {
        guard let dropped = draggedID else { return }
        withAnimation(Self.spring) {
            save(order: dragOrder)
            draggedID = nil
            dragOrder = []
        } completion: {
            if draggedID == nil, frontID == dropped { frontID = nil }
        }
    }

    private func shift(_ card: CardItem, by step: Int) {
        var order = filteredCards.map(\.id)
        guard let index = order.firstIndex(of: card.id), order.indices.contains(index + step) else { return }
        order.move(card.id, toPlaceOf: order[index + step])
        withAnimation(Self.spring) { save(order: order) }
    }

    /// Saves the order of the visible cards. Cards hidden by a filter keep their places between them.
    private func save(order: [UUID]) {
        var visible = order.makeIterator()
        let shown = Set(order)
        let all = cards.sorted(by: CardItem.deckOrder).map { shown.contains($0.id) ? (visible.next() ?? $0.id) : $0.id }
        let positions = Dictionary(all.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        for card in cards where card.sortIndex != positions[card.id] {
            card.sortIndex = positions[card.id] ?? card.sortIndex
        }
        try? modelContext.save()
    }

    // MARK: - Expanded List View

    private var expandedListView: some View {
        LazyVStack(spacing: 20) {
            ForEach(filteredCards) { card in
                CardRowView(card: card)
                    .onTapGesture {
                        let generator = UIImpactFeedbackGenerator(style: .light)
                        generator.impactOccurred()
                        selectedCard = card
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
    }

    // MARK: - Empty State

    private var emptyStateView: some View {
        VStack(spacing: 24) {
            ZStack {
                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: 110, height: 110)

                Image(systemName: "creditcard.and.123")
                    .font(.system(size: 48))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color(hex: "#818CF8")!, Color(hex: "#C084FC")!],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }

            VStack(spacing: 8) {
                Text("Your Vault is Empty")
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .foregroundStyle(.white)

                Text("Add credit cards, IDs, passports, loyalty passes, or membership cards.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.6))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }

            Button {
                showAddSheet = true
            } label: {
                Label("Add First Card", systemImage: "plus")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 32)
                    .padding(.vertical, 14)
                    .background(
                        LinearGradient(
                            colors: [Color(hex: "#4F46E5")!, Color(hex: "#7C3AED")!],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        in: Capsule()
                    )
                    .shadow(color: Color(hex: "#4F46E5")!.opacity(0.4), radius: 10, y: 5)
            }
            .padding(.top, 4)
        }
    }

    // MARK: - Category Filter Chips

    private var categoryChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                chipButton(name: "All", isSelected: selectedCategory == nil) {
                    withAnimation(.spring(response: 0.3)) {
                        selectedCategoryID = nil
                        focusedCardId = nil
                    }
                }

                ForEach(categories) { category in
                    chipButton(
                        name: category.name,
                        color: category.color,
                        isSelected: selectedCategoryID == category.id
                    ) {
                        withAnimation(.spring(response: 0.3)) {
                            selectedCategoryID = (selectedCategoryID == category.id) ? nil : category.id
                            focusedCardId = nil
                        }
                    }
                }
            }
            .padding(.horizontal, 18)
        }
    }

    private func chipButton(name: String, color: Color = .white, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(name)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(isSelected ? .white : .white.opacity(0.65))
                .padding(.horizontal, 16)
                .padding(.vertical, 7)
                .background(
                    isSelected ? AnyShapeStyle(color.opacity(0.35)) : AnyShapeStyle(.white.opacity(0.08)),
                    in: Capsule()
                )
                .overlay(
                    Capsule()
                        .stroke(isSelected ? color.opacity(0.65) : .white.opacity(0.1), lineWidth: 1)
                )
        }
    }
}
