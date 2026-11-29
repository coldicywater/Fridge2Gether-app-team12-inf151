import SwiftUI

/// The blue fridge. Living alone it has one Personal shelf; with roommates, Personal and Shared.
/// There's no Almost Expired shelf: the red/yellow sticker ring and the expiry notification cover that.
struct FridgeView: View {
    @Environment(AppStore.self) private var store
    let onFood: (Food) -> Void
    let onCategory: (FridgeCategory) -> Void

    var body: some View {
        // The fridge is the same size alone or with roommates.
        // Alone: one Personal shelf fills it. With roommates: Personal and Shared split it evenly.
        // Both shelves show food in rows of 3 and scroll vertically.
        VStack(spacing: 7) {
            zone(.personal, foods: store.personalFoods,
                 fill: Palette.shelfWhite, titleColor: Palette.ink)
                .frame(maxHeight: .infinity)
            if !store.roommates.isEmpty {
                zone(.shared, foods: store.sharedFoods,
                     fill: Palette.sharedGreen, titleColor: Palette.sharedText)
                    .frame(maxHeight: .infinity)
            }
        }
        .frame(height: 440)
        .padding(EdgeInsets(top: 15, leading: 15, bottom: 22, trailing: 15))
        .frame(maxWidth: 330)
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
        let shown = store.personalFoods + store.sharedFoods
        if let added = shown.first(where: { store.justAddedFoodIds.contains($0.id) }) { return added.id }
        return shown.first?.id
    }

    @ViewBuilder
    private func sticker(_ food: Food) -> some View {
        let button = Button { onFood(food) } label: {
            StickerView(
                food: food,
                highlighted: store.highlightedFoodIds.contains(food.id),
                badge: food.ownerId != store.uid ? food.ownerName : nil
            )
        }
        .buttonStyle(.plain)
        // The tour points at the food you just added, or else the first food on the top shelf.
        if food.id == tourFoodId {
            button.tutorialTarget(.food)
        } else {
            button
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
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 12) {
                        ForEach(foods) { food in sticker(food) }
                    }
                    .padding(.horizontal, 6)
                    .padding(.top, 10)
                    .padding(.bottom, 16)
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
        .tutorialTarget(category == .shared ? .sharedShelf : .personalShelf)
        .onTapGesture { onCategory(category) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(category.title), \(foods.count) items")
    }
}
