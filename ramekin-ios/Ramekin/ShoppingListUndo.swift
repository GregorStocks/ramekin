import CoreData
import Foundation

/// A snapshot lets us restore a synced deletion or undo a checkbox change
/// without overwriting edits to the other fields.
struct ShoppingListUndo: Identifiable, Equatable {
    struct Item: Equatable {
        let id: UUID
        let item: String?
        let amount: String?
        let note: String?
        let isChecked: Bool
        let sortOrder: Int32
        let categoryOverride: String?
        let category: String?
        let computedCategory: String?
        let sourceRecipeId: UUID?
        let sourceRecipeTitle: String?
        let changeSeq: Int64

        init(_ item: ShoppingItem) {
            id = item.id ?? UUID()
            self.item = item.item
            amount = item.amount
            note = item.note
            isChecked = item.isChecked
            sortOrder = item.sortOrder
            categoryOverride = item.categoryOverride
            category = item.category
            computedCategory = item.computedCategory
            sourceRecipeId = item.sourceRecipeId
            sourceRecipeTitle = item.sourceRecipeTitle
            changeSeq = item.changeSeq
        }
    }

    let id = UUID()
    let message: String
    let items: [Item]
    var isCheckChange = false
}
