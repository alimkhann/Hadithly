import SwiftUI

struct ReaderOpenTarget: Identifiable, Equatable {
    let slug: String
    let name: String
    var volumeId: String?
    var hadithNumber: String?
    var source: ReaderTargetSource = .collection
    var position: ReadingPosition?
    var entrySource: ReaderEntrySource?

    var id: String { "\(slug)-\(volumeId ?? "-")-\(hadithNumber ?? "-")" }

    static func collection(slug: String, name: String, progress: ProgressEntry?) -> Self {
        let origin = ReaderEntrySource.collection(slug)
        guard let progress, progress.collectionSlug == slug, progress.position != nil, let hadith = progress.hadith
        else {
            return Self(slug: slug, name: name, entrySource: origin)
        }
        return resume(progress, hadith: hadith, name: name, entrySource: origin)
    }

    static func resume(
        _ progress: ProgressEntry, hadith: HadithRef, name: String? = nil, entrySource: ReaderEntrySource? = nil
    ) -> Self {
        Self(
            slug: progress.collectionSlug,
            name: name ?? hadith.collectionName,
            volumeId: hadith.volumeId,
            hadithNumber: hadith.hadithNumber,
            source: .continueReading,
            position: progress.position,
            entrySource: entrySource
        )
    }

    static func saved(_ hadith: HadithRef, origin: ReaderEntrySource?) -> Self {
        Self(
            slug: hadith.collectionSlug, name: hadith.collectionName, volumeId: hadith.volumeId,
            hadithNumber: hadith.hadithNumber, source: .saved, entrySource: origin
        )
    }

    static func link(_ link: CanonicalHadithLink) -> Self {
        Self(
            slug: link.collectionSlug, name: link.collectionName,
            hadithNumber: link.providerHadithId, source: .canonicalLink
        )
    }
}

enum ReaderEntrySource: Hashable {
    case collection(String)
    case daily
    case continueReading(String)
    case saved(String)
    case onboarding
}

extension View {
    @ViewBuilder
    func readerEntrySource(_ source: ReaderEntrySource, in namespace: Namespace.ID?) -> some View {
        if #available(iOS 18, *), let namespace {
            matchedTransitionSource(id: source, in: namespace)
        } else {
            self
        }
    }

    func readerEntryCover(item: Binding<ReaderOpenTarget?>, in namespace: Namespace.ID? = nil) -> some View {
        readerEntryCover(item: item, in: namespace) { target in
            ReaderView(
                collectionSlug: target.slug, collectionName: target.name,
                openVolumeId: target.volumeId, openHadithNumber: target.hadithNumber,
                openPosition: target.position, targetSource: target.source
            )
        }
    }

    func readerEntryCover<Destination: View>(
        item: Binding<ReaderOpenTarget?>,
        in namespace: Namespace.ID? = nil,
        @ViewBuilder destination: @escaping (ReaderOpenTarget) -> Destination
    ) -> some View {
        modifier(ReaderEntryCover(item: item, namespace: namespace, reader: destination))
    }
}

private struct ReaderEntryCover<Destination: View>: ViewModifier {
    @Binding var item: ReaderOpenTarget?
    let namespace: Namespace.ID?
    let reader: (ReaderOpenTarget) -> Destination
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.fullScreenCover(item: $item) { target in
            destination(target)
        }
        .transaction(value: item?.id) { transaction in
            if reduceMotion {
                transaction.disablesAnimations = true
            } else if #unavailable(iOS 27) {
                if #unavailable(iOS 18) {
                    transaction.disablesAnimations = true
                } else if item?.entrySource == nil || namespace == nil {
                    transaction.disablesAnimations = true
                }
            }
        }
    }

    @ViewBuilder
    private func destination(_ target: ReaderOpenTarget) -> some View {
        let reader = reader(target).interactiveDismissDisabled()
        if reduceMotion {
            reader
        } else if #available(iOS 18, *), let source = target.entrySource, let namespace {
            reader.navigationTransition(.zoom(sourceID: source, in: namespace))
        } else if #available(iOS 27, *) {
            reader.navigationTransition(.crossFade)
        } else {
            ReaderEntryFade(content: reader)
        }
    }
}

private struct ReaderEntryFade<Content: View>: View {
    let content: Content
    @State private var appeared = false

    var body: some View {
        content
            .opacity(appeared ? 1 : 0)
            .onAppear {
                withAnimation(.easeOut(duration: 0.15)) { appeared = true }
            }
    }
}
