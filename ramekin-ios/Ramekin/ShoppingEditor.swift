import SwiftUI

struct ShoppingEditor: View {
    let item: ShoppingItem
    let store: ShoppingListStore
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var amount: String
    @State private var note: String
    @State private var aisle: String
    @State private var original: ShoppingListUndo.Item

    init(item: ShoppingItem, store: ShoppingListStore) {
        self.item = item
        self.store = store
        _original = State(initialValue: ShoppingListUndo.Item(item))
        _name = State(initialValue: item.item ?? "")
        _amount = State(initialValue: item.amount ?? "")
        _note = State(initialValue: item.note ?? "")
        _aisle = State(initialValue: item.categoryOverride ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Item") {
                    TextField("Item name", text: $name)
                    TextField("Amount", text: $amount)
                    TextField("Note", text: $note, axis: .vertical)
                }
                Picker("Aisle", selection: $aisle) {
                    Text("Auto").tag("")
                    ForEach(store.categoryOrder, id: \.self) { Text($0).tag($0) }
                }
            }
            .navigationTitle("Edit item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }

    private func save() {
        func changed(_ value: String, _ previous: String?) -> String? {
            guard value != (previous ?? "") else { return nil }
            return value.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        store.updateItem(item, name: changed(name, original.item), amount: changed(amount, original.amount),
                         note: changed(note, original.note), aisle: changed(aisle, original.categoryOverride))
        dismiss()
    }
}
