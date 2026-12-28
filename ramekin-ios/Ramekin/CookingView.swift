import SwiftUI

func cookingSteps(_ instructions: String) -> [String] {
    instructions.components(separatedBy: "\n")
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
}

struct CookingView: View {
    let recipe: RecipeResponse
    let scale: Double
    private let steps: [String]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @SceneStorage private var checkedData: Data
    @SceneStorage private var current: Int
    @SceneStorage private var showingSteps: Bool

    init(recipe: RecipeResponse, scale: Double) {
        self.recipe = recipe
        self.scale = scale
        steps = cookingSteps(recipe.instructions)
        let key = "cooking.\(recipe.versionId)"
        _checkedData = SceneStorage(wrappedValue: Data(), "\(key).checked")
        _current = SceneStorage(wrappedValue: 0, "\(key).step")
        _showingSteps = SceneStorage(wrappedValue: recipe.ingredients.isEmpty, "\(key).steps")
    }

    private var checked: Set<Int> {
        (try? JSONDecoder().decode(Set<Int>.self, from: checkedData)) ?? []
    }

    var body: some View {
        NavigationStack {
            VStack {
                if !recipe.ingredients.isEmpty {
                    Picker("Show", selection: $showingSteps) {
                        Text("Ingredients").tag(false)
                        Text("Steps").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)
                }
                Text("\(RecipeScaleSupport.formatScaleLabel(scale)) · Screen stays on")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if showingSteps {
                    instructions
                } else {
                    ingredients
                }
            }
            .navigationTitle(recipe.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Reset") {
                        checkedData = Data()
                        current = 0
                        showingSteps = recipe.ingredients.isEmpty
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Close") { dismiss() } }
            }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = phase == .active }
        .onChange(of: phase) { UIApplication.shared.isIdleTimerDisabled = $0 == .active }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private var ingredients: some View {
        let selected = checked
        return List {
            ForEach(recipe.ingredients.indices, id: \.self) { index in
                let ingredient = recipe.ingredients[index]
                if let section = ingredient.section, index == 0 || recipe.ingredients[index - 1].section != section {
                    Text(section).font(.headline).accessibilityAddTraits(.isHeader)
                }
                Button {
                    var next = checked
                    if !next.insert(index).inserted { next.remove(index) }
                    checkedData = (try? JSONEncoder().encode(next)) ?? Data()
                } label: {
                    HStack(alignment: .firstTextBaseline) {
                        Image(systemName: selected.contains(index) ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(Color.accentColor)
                        VStack(alignment: .leading) {
                            Text(ingredient.formatted(scale: scale, includeAlternatives: true,
                                                      derived: recipe.derivedMeasurements.measurement(forIngredientAt: index)))
                                .strikethrough(selected.contains(index))
                            if let note = ingredient.note { Text(note).font(.body).foregroundStyle(.secondary) }
                        }
                    }
                    .font(.title3)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
                .accessibilityValue(selected.contains(index) ? "Checked" : "Not checked")
            }
        }
        .listStyle(.plain)
    }

    private var instructions: some View {
        VStack {
            ScrollViewReader { proxy in
                List(steps.indices, id: \.self) { index in
                    Button { current = index } label: {
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(index + 1)").bold().foregroundStyle(Color.accentColor)
                            Text(steps[index]).lineSpacing(5)
                        }
                        .font(.title3)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(current == index ? .isSelected : [])
                    .listRowBackground(current == index ? Color.accentColor.opacity(0.17) : Color.clear)
                }
                .listStyle(.plain)
                .onAppear { proxy.scrollTo(current, anchor: .top) }
                .onChange(of: current) { index in proxy.scrollTo(index, anchor: .top) }
            }
            if steps.count > 1 {
                HStack {
                    Button("Previous") { current -= 1 }.disabled(current == 0)
                    Spacer()
                    Button("Next step") { current += 1 }.disabled(current >= steps.count - 1)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .padding(.horizontal)
            }
        }
    }
}
