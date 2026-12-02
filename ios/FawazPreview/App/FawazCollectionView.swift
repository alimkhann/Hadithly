import SwiftUI

struct FawazCollectionView: View {
    let collection: FawazCollection
    let store: FawazStore
    @State private var arabicID: String
    @State private var translationID = ""

    init(collection: FawazCollection, store: FawazStore) {
        self.collection = collection
        self.store = store
        _arabicID = State(initialValue: collection.editions.first(where: \.isArabic)?.id ?? "")
    }

    var body: some View {
        List {
            Section("Reading editions") {
                Picker("Arabic edition", selection: $arabicID) {
                    ForEach(collection.editions.filter(\.isArabic)) { edition in
                        Text(verbatim: edition.name).tag(edition.id)
                    }
                }
                .accessibilityIdentifier("fawaz.arabic.edition")
                Picker("Translation", selection: $translationID) {
                    Text("None").tag("")
                    ForEach(collection.editions.filter { !$0.isArabic }) { edition in
                        Text(verbatim: edition.name).tag(edition.id)
                            .accessibilityIdentifier("fawaz.edition.\(edition.id)")
                    }
                }
                .accessibilityIdentifier("fawaz.translation.edition")
            }
            if let arabic = collection.editions.first(where: { $0.id == arabicID }) {
                let translation = collection.editions.first { $0.id == translationID }
                Section {
                    NavigationLink("Read") {
                        FawazReader(collection: collection, arabic: arabic, translation: translation, store: store)
                    }
                    .accessibilityIdentifier("fawaz.read")
                } footer: {
                    Text("Passage numbers and book references follow Fawaz and may differ from Sunnah.now.")
                }
                Section("Edition details") {
                    editionDetails(arabic)
                    if let translation { editionDetails(translation) }
                }
            }
        }
        .navigationTitle(collection.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func editionDetails(_ edition: FawazEdition) -> some View {
        DisclosureGroup {
            LabeledContent("Edition code", value: edition.id)
            LabeledContent("Catalog credit", value: edition.credit.isEmpty ? "Unspecified" : edition.credit)
            if !edition.source.isEmpty { LabeledContent("Catalog source", value: edition.source) }
            if !edition.comments.isEmpty { Text(verbatim: edition.comments).foregroundStyle(.secondary) }
        } label: {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(verbatim: edition.title)
                    .environment(\.layoutDirection, edition.rightToLeft ? .rightToLeft : .leftToRight)
                Text("\(edition.populated) of \(edition.total) source entries contain text")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("fawaz.coverage.\(edition.id)")
            }
        }
    }
}
