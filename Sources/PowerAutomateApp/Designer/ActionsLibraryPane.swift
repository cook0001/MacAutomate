import PowerAutomateCore
import SwiftUI

struct ActionsLibraryPane: View {
    let onAddAction: (ActionDefinition) -> Void

    @State private var searchText = ""
    @FocusState private var isSearchFocused: Bool
    @State private var favoritesExpanded = true
    @State private var hoveredActionId: String? = nil
    @State private var expandedCategories: Set<ActionCategory> = [.variables, .conditionals, .loops, .flowControl, .messageBoxes]
    @AppStorage("PADFavoriteActionIds") private var favoriteIdsRaw: String = "variables.set,conditionals.if,loops.for_each,message.display,file.read_text"

    private var favoriteIds: Set<String> {
        Set(favoriteIdsRaw.split(separator: ",").map(String.init))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Actions")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(PADTheme.surfaceSecondary)

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                TextField("Search actions", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .focused($isSearchFocused)
                    .onSubmit {
                        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !q.isEmpty, let first = ActionCatalog.shared.search(q).first {
                            onAddAction(first)
                        }
                    }
                Button("") { isSearchFocused = true }
                    .keyboardShortcut("k", modifiers: .command)
                    .frame(width: 0, height: 0)
                    .opacity(0)
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(PADTheme.borderSubtle.opacity(0.6)))
            .padding(8)

            Divider()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        let results = ActionCatalog.shared.search(trimmed)
                        if results.isEmpty {
                            Text("No actions matching \"\(trimmed)\"")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(14)
                        } else {
                            let grouped = Dictionary(grouping: results, by: \.category)
                            ForEach(ActionCategory.allCases.filter { grouped[$0] != nil }) { cat in
                                Text(cat.rawValue)
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 10)
                                    .padding(.top, 8)
                                    .padding(.bottom, 2)
                                ForEach(grouped[cat] ?? []) { def in
                                    actionRow(def)
                                }
                            }
                        }
                    } else {
                        let favs = ActionCatalog.shared.allActions.filter { favoriteIds.contains($0.id) }
                        if !favs.isEmpty {
                            DisclosureGroup(isExpanded: $favoritesExpanded) {
                                VStack(spacing: 1) {
                                    ForEach(favs) { def in
                                        actionRow(def)
                                    }
                                }
                                .padding(.leading, 4)
                            } label: {
                                Label("Favorites", systemImage: "star.fill")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(PADTheme.warningAmber)
                            }
                            .padding(.horizontal, 8)
                            .padding(.top, 4)
                        }

                        ForEach(ActionCategory.allCases) { category in
                            let actions = ActionCatalog.shared.actions(for: category)
                            if !actions.isEmpty {
                                DisclosureGroup(
                                    isExpanded: Binding(
                                        get: { expandedCategories.contains(category) },
                                        set: { isOpen in
                                            if isOpen { expandedCategories.insert(category) }
                                            else { expandedCategories.remove(category) }
                                        }
                                    )
                                ) {
                                    VStack(spacing: 1) {
                                        ForEach(actions) { def in
                                            actionRow(def)
                                        }
                                    }
                                    .padding(.leading, 4)
                                } label: {
                                    HStack(spacing: 8) {
                                        CategoryBadgeView(category: category, size: 18)
                                        Text(category.rawValue)
                                            .font(.system(size: 12.5, weight: .medium))
                                            .lineLimit(1)
                                    }
                                    .padding(.vertical, 3)
                                }
                                .padding(.horizontal, 8)
                            }
                        }
                    }
                }
                .padding(.vertical, 6)
            }
        }
        .background(PADTheme.surfacePrimary)
    }

    private func actionRow(_ def: ActionDefinition) -> some View {
        let isFav = favoriteIds.contains(def.id)
        let isHovered = hoveredActionId == def.id
        return HStack(spacing: 7) {
            CategoryBadgeView(category: def.category, size: 18)
            Text(def.name)
                .font(.system(size: 12))
                .lineLimit(1)
            Spacer()
            if isFav || isHovered {
                Button {
                    toggleFavorite(def.id)
                } label: {
                    Image(systemName: isFav ? "star.fill" : "star")
                        .font(.system(size: 10))
                        .foregroundStyle(isFav ? PADTheme.warningAmber : .secondary.opacity(0.6))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(isHovered ? PADTheme.brandLightBlue : Color.clear, in: RoundedRectangle(cornerRadius: 4))
        .contentShape(Rectangle())
        .onHover { hovering in
            hoveredActionId = hovering ? def.id : (hoveredActionId == def.id ? nil : hoveredActionId)
        }
        .onTapGesture(count: 2) {
            onAddAction(def)
        }
        .draggable(def.id) {
            HStack(spacing: 6) {
                CategoryBadgeView(category: def.category, size: 18)
                Text(def.name).font(.system(size: 12, weight: .medium))
            }
            .padding(6)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
        }
        .help(def.summary)
    }

    private func toggleFavorite(_ id: String) {
        var set = favoriteIds
        if set.contains(id) { set.remove(id) } else { set.insert(id) }
        favoriteIdsRaw = set.sorted().joined(separator: ",")
    }
}
