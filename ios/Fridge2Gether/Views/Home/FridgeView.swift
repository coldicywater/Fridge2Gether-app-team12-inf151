import SwiftUI
import UniformTypeIdentifiers

/// The blue fridge. Living alone it has one Personal shelf; with roommates, Personal and Shared.
/// There's no Almost Expired shelf: the red/yellow sticker ring and the expiry notification cover that.
struct FridgeView: View {
    @Environment(AppStore.self) private var store
    let onFood: (Food) -> Void
    let onCategory: (FridgeCategory) -> Void

    /// The food being dragged to a new spot (long press, then drag).
    @State private var dragging: String?

    /// Two shelves (with roommates): smaller stickers so 6 fit without scrolling.
    private var split: Bool { !store.roommates.isEmpty }

    var body: some View {
        // The fridge is the same size alone or with roommates.
        // Alone: one Personal shelf fills it. With roommates: Personal and Shared split it evenly.
        // Both shelves show food in rows of 3 and scroll vertically.
        VStack(spacing: 7) {
            zone(.personal, foods: store.arranged(store.personalFoods, on: .personal),
                 fill: Palette.shelfWhite, titleColor: Palette.ink)
                .frame(maxHeight: .infinity)
            if split {
                zone(.shared, foods: store.arranged(store.sharedFoods, on: .shared),
                     fill: Palette.sharedGreen, titleColor: Palette.sharedText)
                    .frame(maxHeight: .infinity)
            }
        }
        .frame(height: 440)
        .padding(EdgeInsets(top: 15, leading: 15, bottom: 22, trailing: 15))
        .frame(maxWidth: 330)
        // Dropping anywhere else on the fridge ends the drag too.
        .onDrop(of: [.text], isTargeted: nil) { _ in
            dragging = nil
            return true
        }
        .background(
            RoundedRectangle(cornerRadius: 24)
                .stroke(Color.white.opacity(0.55), style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
                .padding(8)
        )
        .background(UnevenRoundedRectangle(topLeadingRadius: 35, bottomLeadingRadius: 20, bottomTrailingRadius: 20, topTrailingRadius: 35).fill(Palette.fridgeBlue))
        .overlay(UnevenRoundedRectangle(topLeadingRadius: 35, bottomLeadingRadius: 20, bottomTrailingRadius: 20, topTrailingRadius: 35).stroke(Palette.ink, lineWidth: 4))
        .background(
            UnevenRoundedRectangle(topLeadingRadius: 35, bottomLeadingRadius: 20, bottomTrailingRadius: 20, topTrailingRadius: 35)
                .fill(Palette.ink).offset(x: 7, y: 8)
        )
        .background(alignment: .bottom) {
            HStack {
                leg
                Spacer()
                leg
            }
            .padding(.horizontal, 40)
            .offset(y: 13)
        }
    }

    private var leg: some View {
        UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9)
            .fill(Palette.leg)
            .overlay(UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9).stroke(Palette.ink, lineWidth: 3))
            .frame(width: 36, height: 14)
    }

    private var tourFoodId: String? {
        let shown = store.arranged(store.personalFoods, on: .personal) + store.arranged(store.sharedFoods, on: .shared)
        if let added = shown.first(where: { store.justAddedFoodIds.contains($0.id) }) { return added.id }
        return shown.first?.id
    }

    private func sticker(_ food: Food, on shelf: FridgeCategory, shelfFoods: [Food]) -> some View {
        let size: StickerView.Size = split ? .compact : .regular
        let badge = food.ownerId != store.uid ? food.ownerName : nil
        return Button { onFood(food) } label: {
            StickerView(
                food: food,
                size: size,
                highlighted: store.highlightedFoodIds.contains(food.id),
                badge: badge
            )
        }
        .buttonStyle(.plain)
        .opacity(dragging == food.id ? 0.3 : 1)
        // Keep the lifted sticker round (the system otherwise lifts it on a white square).
        .contentShape(.dragPreview, StickerDragShape(size: size, badge: badge != nil))
        // Long press and drag to rearrange, like apps on the home screen.
        .onDrag {
            dragging = food.id
            return NSItemProvider(object: food.id as NSString)
        } preview: {
            StickerView(food: food, size: size, showLabel: false, badge: badge)
                .contentShape(.dragPreview, StickerDragShape(size: size, badge: badge != nil))
        }
        .onDrop(of: [.text], delegate: ShelfDropDelegate(
            target: food.id, shelf: shelf, shelfFoods: shelfFoods, dragging: $dragging, store: store))
        // The tour points at the food you just added, or else the first food on the top shelf.
        // The marker sits in the background so the sticker itself keeps its identity (food.id).
        // Wrapping the sticker in if/else, or giving it .id(.food), made the grid lose track of it
        // when the order changed (e.g. after editing the expiry date) and left a faded copy behind.
        .background {
            if food.id == tourFoodId {
                Color.clear.tutorialTarget(.food)
            }
        }
    }

    private func zone(_ category: FridgeCategory, foods: [Food], fill: Color, titleColor: Color,
                      border: Color = Palette.ink, inset: Color? = nil) -> some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 15).fill(fill)
            if let inset {
                RoundedRectangle(cornerRadius: 13).stroke(inset, lineWidth: 3).padding(3)
            }
            // Shelf lip at the bottom.
            VStack {
                Spacer()
                Rectangle().fill(.white).frame(height: 7)
                    .overlay(alignment: .top) { Rectangle().fill(border).frame(height: 3) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 15))

            VStack(spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text(category.title)
                        .font(AppFont.hand(19))
                        .foregroundStyle(titleColor)
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.top, 6)

                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3),
                              spacing: split ? 8 : 12) {
                        ForEach(foods) { food in sticker(food, on: category, shelfFoods: foods) }
                    }
                    .padding(.horizontal, 6)
                    .padding(.top, split ? 6 : 10)
                    .padding(.bottom, split ? 8 : 16)
                }
                .padding(.bottom, 7)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 15).stroke(border, lineWidth: 3))
        .overlay {
            if foods.isEmpty {
                Text("Nothing here yet")
                    .font(AppFont.hand(18))
                    .foregroundStyle(Palette.muted)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 15))
        .onDrop(of: [.text], isTargeted: nil) { _ in
            dragging = nil
            return true
        }
        .tutorialTarget(category == .shared ? .sharedShelf : .personalShelf)
        .onTapGesture { onCategory(category) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(category.title), \(foods.count) items")
    }
}

/// Moves the dragged food into the spot it's hovering over, on the same shelf.
private struct ShelfDropDelegate: DropDelegate {
    let target: String
    let shelf: FridgeCategory
    let shelfFoods: [Food]
    @Binding var dragging: String?
    let store: AppStore

    func dropEntered(info: DropInfo) {
        guard let dragged = dragging, dragged != target else { return }
        var ids = shelfFoods.map(\.id)
        // Food from the other shelf stays where it is.
        guard let from = ids.firstIndex(of: dragged), let to = ids.firstIndex(of: target) else { return }
        withAnimation(.spring(duration: 0.25)) {
            ids.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
            store.setShelfOrder(ids, on: shelf)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
    }
}
