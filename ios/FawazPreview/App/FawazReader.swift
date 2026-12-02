import SwiftUI
import UIKit

struct FawazReader: View {
    let collection: FawazCollection
    let arabic: FawazEdition
    let translation: FawazEdition?
    let store: FawazStore
    @State private var outline: FawazOutline?
    @State private var selectedIndex = 0
    @State private var showingContents = false
    @State private var outlineFailed = false

    var body: some View {
        Group {
            if let outline, outline.passages.indices.contains(selectedIndex) {
                FawazPassageView(
                    reference: outline.passages[selectedIndex], arabic: arabic, translation: translation, store: store
                )
                .id(outline.passages[selectedIndex].id)
                .safeAreaInset(edge: .bottom) { pagination(outline) }
            } else if outlineFailed || outline != nil {
                ContentUnavailableView(
                    "No passages open", systemImage: "book.closed",
                    description: Text("Return to the collection or import a fresh catalog."))
            } else {
                ProgressView("Opening Contents…")
            }
        }
        .navigationTitle(collection.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Contents", systemImage: "list.bullet") { showingContents = true }
                    .labelStyle(.iconOnly)
                    .disabled(outline?.passages.isEmpty != false)
                    .accessibilityIdentifier("fawaz.contents")
            }
        }
        .sheet(isPresented: $showingContents) {
            if let outline {
                FawazContents(outline: outline) { reference in
                    if let index = outline.passages.firstIndex(of: reference) { selectedIndex = index }
                    showingContents = false
                }
            }
        }
        .onChange(of: selectedIndex) { _, index in
            if UIAccessibility.isVoiceOverRunning, let outline, outline.passages.indices.contains(index) {
                UIAccessibility.post(notification: .announcement, argument: "Fawaz #\(outline.passages[index].id)")
            }
        }
        .task {
            do {
                outline = try await store.outline(arabic: arabic, translation: translation)
            } catch {
                outlineFailed = true
            }
        }
    }

    private func pagination(_ outline: FawazOutline) -> some View {
        HStack {
            Button("Previous passage", systemImage: "chevron.backward") { selectedIndex -= 1 }
                .accessibilityIdentifier("fawaz.previous")
                .accessibilityValue("Fawaz #\(outline.passages[selectedIndex].id)")
                .disabled(selectedIndex == 0)
            Spacer()
            Button("Next passage", systemImage: "chevron.forward") { selectedIndex += 1 }
                .accessibilityIdentifier("fawaz.next")
                .accessibilityValue("Fawaz #\(outline.passages[selectedIndex].id)")
                .disabled(selectedIndex == outline.passages.count - 1)
        }
        .labelStyle(.iconOnly)
        .font(.body.weight(.semibold))
        .buttonStyle(.bordered)
        .controlSize(.large)
        .padding(.horizontal, Theme.Spacing.lg)
        .padding(.vertical, Theme.Spacing.sm)
        .background(.regularMaterial)
    }
}

private struct FawazPassageView: View {
    let reference: FawazReference
    let arabic: FawazEdition
    let translation: FawazEdition?
    let store: FawazStore
    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .body) private var translationSize = 17.0
    @State private var reading: FawazReading?
    @State private var failed = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text("Fawaz #\(reference.id)")
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("fawaz.number")
                    Text("\(bookLabel(reference.book)) · Passage \(reference.numberInBook)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if let reading {
                    arabicLayer(reading.arabic)
                    if let translation {
                        Divider()
                        translationLayer(
                            reading.translation, edition: translation,
                            matchingArabicNumber: reading.arabic?.arabicNumber)
                    }
                } else if failed {
                    Text("This passage could not be read.").foregroundStyle(.secondary)
                } else {
                    ProgressView("Opening passage…")
                }
            }
            .frame(maxWidth: 640, alignment: .leading)
            .padding(Theme.Spacing.xl)
            .frame(maxWidth: .infinity)
        }
        .task {
            do {
                reading = try await store.reading(arabic: arabic, translation: translation, reference: reference.id)
            } catch {
                failed = true
            }
        }
    }

    private func arabicLayer(_ entry: FawazText?) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text(verbatim: arabic.name).font(.headline)
            if let entry, !entry.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let palette = ReaderPalette.resolved(.system, systemDark: colorScheme == .dark)
                ReaderArabicText(text: entry.text, size: 26, font: .amiri, color: palette.textPrimary)
            } else {
                Text("No Arabic text at this Fawaz number.")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("fawaz.arabic.missing")
            }
            if let arabicNumber = entry?.arabicNumber, arabicNumber != reference.id {
                Text("Arabic source number \(arabicNumber)").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func translationLayer(
        _ entry: FawazText?, edition: FawazEdition, matchingArabicNumber: String?
    ) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text(verbatim: edition.name).font(.headline)
            if let entry, !entry.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(verbatim: entry.text)
                    .font(Theme.translation(translationSize))
                    .lineSpacing(7)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.layoutDirection, edition.rightToLeft ? .rightToLeft : .leftToRight)
                    .accessibilityIdentifier("fawaz.translation.text")
            } else {
                Text("No \(edition.language) translation at this Fawaz number.")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("fawaz.translation.missing")
            }
            if let arabicNumber = entry?.arabicNumber, arabicNumber != reference.id,
                arabicNumber != matchingArabicNumber
            {
                Text("Arabic source number in this edition: \(arabicNumber)").font(.footnote).foregroundStyle(
                    .secondary)
            }
        }
    }
}

private struct FawazContents: View {
    let outline: FawazOutline
    let onSelect: (FawazReference) -> Void
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ForEach(outline.books) { book in
                        NavigationLink {
                            List(book.passages) { row($0) }
                                .navigationTitle(bookLabel(book.id))
                                .navigationBarTitleDisplayMode(.inline)
                        } label: {
                            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                                Text(bookLabel(book.id)).font(.headline)
                                if !book.heading.isEmpty {
                                    Text(verbatim: book.heading)
                                        .foregroundStyle(.secondary)
                                        .environment(\.layoutDirection, book.rightToLeft ? .rightToLeft : .leftToRight)
                                }
                                Text("\(book.passages.count) passages").font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityIdentifier("fawaz.book.\(book.id)")
                    }
                } else {
                    let number = search.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(
                        of: "#", with: "")
                    let matches = outline.passages.filter { $0.id.hasPrefix(number) }
                    if matches.isEmpty {
                        ContentUnavailableView("No matching numbers", systemImage: "magnifyingglass")
                    } else {
                        ForEach(matches) { row($0) }
                    }
                }
            }
            .searchable(text: $search, prompt: "Find a Fawaz number")
            .navigationTitle("Contents")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func row(_ reference: FawazReference) -> some View {
        Button {
            onSelect(reference)
        } label: {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text("Fawaz #\(reference.id)")
                Text("\(bookLabel(reference.book)) · Passage \(reference.numberInBook)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier("fawaz.jump.\(reference.id)")
    }
}

private func bookLabel(_ number: Int) -> String {
    number == 0 ? "Introduction" : "Book \(number)"
}
