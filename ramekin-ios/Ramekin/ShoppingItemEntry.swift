import SwiftUI

/// Outside the list so the fields stay visible at every scroll position,
/// including when the keyboard is up or the first item replaces the empty state.
struct ShoppingItemEntry: View {
    let store: ShoppingListStore
    @State private var name = ""
    @State private var amount = ""
    @State private var feedback: String?
    @State private var failed = false
    @FocusState private var focused: Field?
    @Environment(\.dynamicTypeSize) private var typeSize

    private enum Field { case name, amount }

    var body: some View {
        VStack(spacing: 6) {
            if let feedback {
                Label(feedback, systemImage: failed ? "exclamationmark.triangle" : "checkmark.circle")
                    .font(.footnote)
                    .foregroundColor(failed ? .red : .secondary)
                    .lineLimit(2)
            }
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 6))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                TextField("Add an item", text: $name)
                    .accessibilityLabel("Item name")
                    .focused($focused, equals: .name)
                TextField("Amount", text: $amount)
                    .accessibilityLabel("Amount (optional)")
                    .focused($focused, equals: .amount)
                    .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : 90)
                HStack(spacing: 4) {
                    Button("Add", action: add)
                        .buttonStyle(.borderedProminent)
                        .disabled(trimmedName.isEmpty)
                    if focused != nil {
                        Button { focused = nil } label: {
                            Image(systemName: "keyboard.chevron.compact.down")
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .foregroundColor(.secondary)
                        .accessibilityLabel("Hide keyboard")
                    }
                }
            }
            .textFieldStyle(.roundedBorder)
            .submitLabel(.send)
            .onSubmit(add)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemBackground))
        .task(id: feedback) {
            guard feedback != nil, !failed else { return }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if !Task.isCancelled { feedback = nil }
        }
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func add() {
        let item = trimmedName
        guard !item.isEmpty else { return }
        let quantity = amount.trimmingCharacters(in: .whitespacesAndNewlines)
        failed = !store.addItem(name: item, amount: quantity.isEmpty ? nil : quantity)
        if failed {
            feedback = "Couldn’t add this item. Sign in and try again."
        } else {
            name = ""
            amount = ""
            feedback = "Added \(item)"
        }
        // Return resigns the field after onSubmit. Restore it once that finishes.
        DispatchQueue.main.async { focused = .name }
        UIAccessibility.post(notification: .announcement, argument: feedback)
    }
}
