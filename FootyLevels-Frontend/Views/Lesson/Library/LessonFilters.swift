import SwiftUI

/// Search, a chip per filter facet, and the active filters as removable chips.
struct LessonFilterBar: View {
    @Bindable var model: LessonCatalogModel
    @State private var openFacet: CatalogFilters.Facet?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(SL.muted)
                    .accessibilityHidden(true)
                TextField("Search moves, techniques, positions", text: $model.query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                if !model.query.isEmpty {
                    Button { model.query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(SL.muted)
                    }
                    .accessibilityLabel("Clear search")
                    .minimumTapArea()
                }
            }
            .font(.system(.callout))
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(SL.card, in: Capsule())

            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(CatalogFilters.Facet.allCases) { facet in
                        let chosen = model.filters.values(facet).count
                        Button { openFacet = facet } label: {
                            HStack(spacing: 4) {
                                Text(chosen > 0 ? "\(facet.label) · \(chosen)" : facet.label)
                                Image(systemName: "chevron.down").font(.system(.caption2, weight: .bold))
                            }
                            .font(.system(.footnote, weight: .semibold))
                            .foregroundStyle(chosen > 0 ? SL.onGreen : SL.ink)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 36)
                            .background(chosen > 0 ? SL.green : SL.card, in: Capsule())
                            .overlay(Capsule().strokeBorder(chosen > 0 ? .clear : SL.cardBorder))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(facet.label)
                        .accessibilityValue(chosen > 0 ? "\(chosen) selected" : "Any")
                        .accessibilityHint("Opens the \(facet.label.lowercased()) filter")
                    }
                }
            }
            .scrollIndicators(.hidden)

            let chips = model.activeChips
            if !chips.isEmpty {
                FlowRow(spacing: 8) {
                    ForEach(chips, id: \.label) { chip in
                        Button { model.filters.toggle(chip.facet, chip.value) } label: {
                            HStack(spacing: 4) {
                                Text(chip.label)
                                Image(systemName: "xmark").font(.system(.caption2, weight: .bold))
                            }
                            .font(.system(.caption, weight: .semibold))
                            .foregroundStyle(SL.presetActiveText)
                            .padding(.horizontal, 10)
                            .frame(minHeight: 30)
                            .background(SL.presetActive, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(chip.label)")
                    }
                    Button("Clear all") { model.clearFilters() }
                        .font(.system(.caption, weight: .semibold))
                        .foregroundStyle(SL.link)
                        .frame(minHeight: 30)
                }
            }
        }
        .sheet(item: $openFacet) { facet in
            LessonFilterSheet(model: model, facet: facet)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(SL.page)
        }
    }
}

/// One facet's values with a tick, and how many lessons match each option.
struct LessonFilterSheet: View {
    @Bindable var model: LessonCatalogModel
    let facet: CatalogFilters.Facet
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(model.options(facet), id: \.value) { option in
                        let isOn = model.filters.contains(facet, option.value)
                        let count = model.count(adding: option.value, to: facet)
                        Button { model.filters.toggle(facet, option.value) } label: {
                            HStack {
                                Text(option.label)
                                    .foregroundStyle(count == 0 && !isOn ? SL.muted : SL.ink)
                                Spacer()
                                Text("\(count)")
                                    .monospacedDigit()
                                    .foregroundStyle(SL.muted)
                                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(isOn ? SL.tint : SL.muted)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(SL.card)
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                        .accessibilityValue("\(count) \(count == 1 ? "lesson" : "lessons")")
                    }
                } footer: {
                    Text("Pick one or more. Numbers show lessons matching each option with your other filters.")
                        .foregroundStyle(SL.muted)
                }
            }
            .scrollContentBackground(.hidden)
            .background(SL.page)
            .navigationTitle(facet.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !model.filters.values(facet).isEmpty {
                        Button("Clear") { model.filters.clear(facet) }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Show \(model.results.count)") { dismiss() }
                }
            }
        }
        .background(SL.page)
        .tint(SL.tint)
    }
}

/// While searching or filtering: one grid of what matches, or a way back out.
struct LessonResultsGrid: View {
    let model: LessonCatalogModel
    @ScaledMetric(relativeTo: .callout) private var cardWidth: CGFloat = 168

    var body: some View {
        let results = model.results
        VStack(alignment: .leading, spacing: 12) {
            LearnSectionHeader(title: "Results", note: results.count == 1 ? "1 lesson" : "\(results.count) lessons")
            if results.isEmpty {
                ContentUnavailableView {
                    Label("No lessons match", systemImage: "line.3.horizontal.decrease.circle")
                } description: {
                    Text("Try fewer filters, or another role.")
                } actions: {
                    Button("Clear search and filters") { model.clearFilters() }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: min(cardWidth, 300)), spacing: 12, alignment: .top)],
                          alignment: .leading, spacing: 18) {
                    ForEach(results) { item in
                        LessonCard(item: item, taxonomy: model.taxonomy)
                    }
                }
            }
        }
    }
}
