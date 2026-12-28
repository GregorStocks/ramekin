import SwiftUI

enum AddToShoppingListSheetSupport {
    static func ingredientsForShoppingList(
        recipe: RecipeResponse,
        selectedIngredients: Set<Int>,
        scale: Double
    ) -> [(name: String, amount: String?)] {
        recipe.ingredients.enumerated().compactMap { index, ingredient in
            guard selectedIngredients.contains(index) else {
                return nil
            }

            return (
                name: ingredient.item,
                amount: formattedAmount(ingredient, scale: scale)
            )
        }
    }

    static func formattedAmount(_ ingredient: Ingredient, scale: Double) -> String? {
        guard let measurement = ingredient.measurements.first else {
            return nil
        }

        let scaledAmount = RecipeScaleSupport.scaleAmount(measurement.amount, by: scale)
        let amount = [scaledAmount, measurement.unit]
            .compactMap { value -> String? in
                guard let value else {
                    return nil
                }

                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? nil : trimmed
            }
            .joined(separator: " ")

        return amount.isEmpty ? nil : amount
    }
}

struct AddToShoppingListSheet: View {
    let recipe: RecipeResponse
    let scale: Double
    @Binding var isPresented: Bool
    var onAdded: (Set<UUID>) -> Void = { _ in }

    @State private var selectedIngredients: Set<Int> = []
    @StateObject private var flow = AddSheetFlow()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    EmptyView()
                } header: {
                    HStack {
                        Text("Select ingredients to add")
                        Spacer()
                        Button(allSelected ? "Deselect All" : "Select All") {
                            if allSelected {
                                selectedIngredients.removeAll()
                            } else {
                                selectedIngredients = Set(0..<recipe.ingredients.count)
                            }
                        }
                        .font(.caption)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                }
                .disabled(flow.isConfirmed)

                ForEach(recipe.shoppingGroups, id: \.category) { group in
                    Section(group.category) {
                        ForEach(group.ingredientIndices, id: \.self) { index in
                            ingredientRow(index: index, ingredient: recipe.ingredients[index])
                        }
                    }
                }
                // Rows stay put under the confirmation overlay, so the
                // count it shows can't change.
                .disabled(flow.isConfirmed)

                if let error = flow.error {
                    Section {
                        Text(error)
                            .foregroundColor(.red)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Add to Shopping List")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        flow.cancel()
                        isPresented = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add \(selectedIngredients.count)") {
                        addToShoppingList()
                    }
                    // Stays disabled during the success overlay so a second
                    // tap can't add the ingredients twice.
                    .disabled(selectedIngredients.isEmpty || flow.isConfirmed)
                }
            }
            .onAppear {
                // Select all by default
                selectedIngredients = Set(0..<recipe.ingredients.count)
            }
            .onDisappear {
                // A swipe-down dismissal must not leave a pending close that
                // would dismiss the next presentation of this sheet.
                flow.cancel()
            }
            .overlay {
                if let confirmation = flow.confirmation {
                    AddSheetConfirmation(message: confirmation)
                }
            }
        }
    }

    private func ingredientRow(index: Int, ingredient: Ingredient) -> some View {
        Button {
            if selectedIngredients.contains(index) {
                selectedIngredients.remove(index)
            } else {
                selectedIngredients.insert(index)
            }
        } label: {
            HStack {
                Image(systemName: selectedIngredients.contains(index) ? "checkmark.circle.fill" : "circle")
                    .foregroundColor(selectedIngredients.contains(index) ? .orange : .secondary)
                    .font(.title3)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(ingredient.formatted(scale: scale))
                        .foregroundColor(.primary)

                    if let note = ingredient.note, !note.isEmpty {
                        Text(note)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .italic()
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityValue(selectedIngredients.contains(index) ? "Selected" : "Not selected")
        .accessibilityIdentifier("shopping-ingredient-\(index)")
    }

    private var allSelected: Bool {
        selectedIngredients.count == recipe.ingredients.count
    }

    private func addToShoppingList() {
        let ingredients = AddToShoppingListSheetSupport.ingredientsForShoppingList(
            recipe: recipe,
            selectedIngredients: selectedIngredients,
            scale: scale
        )
        let confirmation = ingredients.count == 1 ? "Added 1 item" : "Added \(ingredients.count) items"
        flow.submit(
            confirmation: confirmation,
            dismiss: { isPresented = false },
            add: {
                let ids = try ShoppingListStore.shared.addItemsFromRecipe(
                    ingredients: ingredients,
                    recipeId: recipe.id,
                    recipeTitle: recipe.title
                )
                onAdded(ids)
            }
        )
    }
}

// Preview requires mock data that matches generated types - skipped
