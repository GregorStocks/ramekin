import SwiftUI

struct RecipeListFilterBar: View {
    let availableTags: [SyncTag]
    let selectedTags: Set<String>
    let photoFilter: PhotoFilter
    let advancedFilterLabel: String
    let hasAdvancedFilters: Bool
    let hasActiveFilters: Bool
    let onOpenAdvancedFilters: () -> Void
    let onToggleTag: (String) -> Void
    let onClearFilters: () -> Void
    @State private var showingTagFilters = false

    private var selectedTagNames: [String] {
        selectedTags.sorted()
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            chips.fixedSize(horizontal: true, vertical: false)
            ScrollView(.horizontal, showsIndicators: false) { chips }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(isPresented: $showingTagFilters) {
            RecipeTagFiltersSheet(
                availableTags: availableTags,
                selectedTags: selectedTags,
                onToggleTag: onToggleTag
            )
        }
    }

    private var chips: some View {
        HStack(spacing: 8) {
            advancedFiltersButton
            if photoFilter != .any {
                Button(action: onOpenAdvancedFilters) { chipView(text: photoFilter.label, isSelected: true) }
            }
            tagFiltersButton

            ForEach(selectedTagNames, id: \.self) { tagName in
                Button {
                    onToggleTag(tagName)
                } label: {
                    HierarchicalTagChip(name: tagName, isSelected: true)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Removes this tag filter")
            }

            if hasActiveFilters {
                Button {
                    onClearFilters()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear Filters")
            }
        }
        // The chips' 44pt hit areas supply the bar's vertical spacing.
        .padding(.horizontal)
    }

    private var advancedFiltersButton: some View {
        Button {
            onOpenAdvancedFilters()
        } label: {
            chipView(
                text: advancedFilterLabel,
                icon: "line.3.horizontal.decrease.circle",
                isSelected: hasAdvancedFilters
            )
        }
        .buttonStyle(.plain)
    }

    private var tagFiltersButton: some View {
        Button {
            showingTagFilters = true
        } label: {
            chipView(
                text: selectedTags.isEmpty ? "Tags" : "\(selectedTags.count) tag\(selectedTags.count == 1 ? "" : "s")",
                icon: "tag",
                isSelected: !selectedTags.isEmpty
            )
        }
        .buttonStyle(.plain)
    }

    private func chipView(text: String? = nil, icon: String? = nil, isSelected: Bool) -> some View {
        HStack(spacing: 4) {
            if let icon = icon {
                Image(systemName: icon)
                    .font(.caption)
            }
            if let text = text {
                Text(text)
                    .font(.caption)
                    .fontWeight(.medium)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(isSelected ? Color.orange : Color(.systemGray5))
        .foregroundColor(isSelected ? .black : .primary)
        .clipShape(Capsule())
        // Grow the hit area to 44pt without changing the capsule's look.
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct RecipeTagFiltersSheet: View {
    let availableTags: [SyncTag]
    let selectedTags: Set<String>
    let onToggleTag: (String) -> Void

    @Environment(\.dismiss) private var dismiss

    private var groupedTags: [TagHierarchySupport.TagGroup<SyncTag>] {
        TagHierarchySupport.groups(for: availableTags)
    }

    var body: some View {
        NavigationStack {
            List {
                if groupedTags.isEmpty {
                    Section {
                        Text("No tags available yet.")
                            .foregroundColor(.secondary)
                    }
                } else {
                    ForEach(groupedTags) { group in
                        Section(group.title) {
                            tagGrid(group.items)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Tag Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }

    private func tagGrid(_ tags: [SyncTag]) -> some View {
        FlexibleTagGrid(items: tags, id: \.id) { tag in
            Button {
                onToggleTag(tag.name)
            } label: {
                HierarchicalTagChip(
                    name: tag.name,
                    isSelected: selectedTags.contains(tag.name)
                )
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

struct FlexibleTagGrid<Item, ID: Hashable, Content: View>: View {
    let items: [Item]
    let id: KeyPath<Item, ID>
    let content: (Item) -> Content

    private let columns = [
        GridItem(.adaptive(minimum: 110), alignment: .leading)
    ]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
            ForEach(items, id: id) { item in
                content(item)
            }
        }
        .padding(.vertical, 4)
    }
}
