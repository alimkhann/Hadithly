import RevenueCat
import StoreKit
import SwiftUI

struct QuotaPaywallView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.readerSystemDark) private var systemDark
    @Environment(\.colorScheme) private var scheme
    @State private var selected: String?
    @State private var reportedAvailability: Set<Bool> = []
    @State private var attemptedRevision: Int?
    @State private var attemptedUnlock = false
    @State private var didUnlock = false
    @State private var didDismiss = false
    @State private var restoring = false
    @State private var performingOperation = false
    @State private var welcome = false
    @State private var previewStage: PaywallCheckoutStage = .plans
    @State private var redeemSheet = false
    @State private var redemption: PurchaseManager.RedemptionTicket?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var isReaderSheet = false
    let onUnlocked: () -> Void

    private var localStorePreview: Bool { AppMode.isFunctionalLocalPreview && !environment.purchases.isConfigured }
    private var checkoutStage: PaywallCheckoutStage {
        if localStorePreview { return previewStage }
        if welcome && environment.purchases.hasProEntitlement { return .welcome }
        if performingOperation && !restoring {
            return environment.purchases.outcome == .syncing ? .confirming : .contactingStore
        }
        return .plans
    }

    private var displayedPackages: [Package] {
        environment.purchases.packages.filter {
            ($0.packageType == .annual || $0.packageType == .monthly)
                && PaywallPricing.hasLocalizedCharge($0.storeProduct.localizedPriceString)
        }
    }
    private var package: Package? { displayedPackages.first { $0.identifier == selected } }
    private var monthlyPackage: Package? { displayedPackages.first { $0.packageType == .monthly } }
    private var annualPackage: Package? { displayedPackages.first { $0.packageType == .annual } }
    private var busy: Bool { performingOperation || environment.purchases.isPurchasing }
    private var annualSavingsPercent: Int? {
        guard let monthly = monthlyPackage?.storeProduct,
            let annual = annualPackage?.storeProduct
        else { return nil }
        return PaywallPricing.annualSavingsPercent(
            monthlyPrice: monthly.price,
            monthlyCurrencyCode: monthly.currencyCode,
            annualPrice: annual.price,
            annualCurrencyCode: annual.currencyCode
        )
    }

    var body: some View {
        PlusPaywallLayout(
            onClose: close,
            accent: PaywallAccent.color(
                for: environment.preferences.preferences.appScenery(systemDark: systemDark ?? (scheme == .dark))),
            checkoutStage: checkoutStage, onWelcomeContinue: finishWelcome,
            onPreviewSuccess: {
                previewStage = .previewWelcome
                AppHaptics.notification(.success)
            },
            onPreviewCancel: { previewStage = .plans }, onPreviewContinue: finishPreviewWelcome
        ) {
            PaywallHeading(showsQuotaExhausted: isReaderSheet)
        } content: {
            VStack(spacing: Theme.Spacing.md) {
                if environment.purchases.isLoading {
                    ProgressView().frame(minHeight: 56)
                } else if environment.purchases.hasProEntitlement {
                    Label("Hadithly+ is active", systemImage: "checkmark.circle.fill")
                        .appFont(.headline)
                        .frame(maxWidth: .infinity, minHeight: 56)
                } else if localStorePreview {
                    PaywallPlanSelectionGroup(selectedID: selected) {
                        ForEach([true, false], id: \.self) { annual in
                            let identifier = annual ? "local-preview-annual" : "local-preview-monthly"
                            PaywallPlanOption(
                                annual: annual, isSelected: selected == identifier, price: nil,
                                savingsPercent: nil, enabled: true, planID: identifier,
                                previewSelectable: true
                            ) { selected = identifier }
                        }
                    }
                    Text("Local subscription preview. Prices and purchases require the Apple sandbox build.")
                        .appFont(.footnote).foregroundStyle(ReaderPalette.dark.textSecondary)
                        .multilineTextAlignment(.center)
                } else {
                    PaywallPlanSelectionGroup(selectedID: selected) {
                        ForEach(orderedPackages, id: \.identifier) { option in
                            offerRow(option)
                        }
                    }
                    if displayedPackages.isEmpty {
                        Button("la2.retry") { Task { await loadPlans() } }
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .accessibilityIdentifier("paywall.retryPlans")
                    }
                }

            }
            PaywallFeatures()
            PaywallRenewalNotice()
            PaywallLegalActions(
                terms: environment.config.termsOfUseURL, privacy: environment.config.privacyPolicyURL,
                restoreDisabled: busy || localStorePreview,
                redeemDisabled: busy || !environment.purchases.canRedeemOfferCode,
                redeem: redeemOfferCode, restore: restorePurchases)
        } footer: {
            VStack(spacing: Theme.Spacing.xs) {
                outcomeNotice
                if !localStorePreview && environment.purchases.outcome != .pending
                    && environment.purchases.outcome != .cancelled,
                    let message = environment.purchases.errorMessage
                {
                    RuntimeStatusNotice(source: message)
                        .appFont(.subheadline)
                        .foregroundStyle(ReaderPalette.dark.textSecondary)
                        .multilineTextAlignment(.center)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if busy && environment.purchases.outcome != .syncing {
                HStack(spacing: Theme.Spacing.sm) {
                    ProgressView()
                    Text("la2.checking")
                }.appFont(.subheadline)
            }
            if environment.purchases.hasProEntitlement {
                PlusPaywallCTA(title: "la2.close", action: close)
            } else if localStorePreview {
                PlusPaywallCTA(title: "Preview purchase") {
                    AppHaptics.impact(.soft)
                    previewStage = .previewStore
                }
                .accessibilityIdentifier("paywall.previewPurchase")
            } else {
                PlusPaywallCTA(
                    title: package == nil
                        ? "la2.continue"
                        : (package?.packageType == .annual ? "la2.subscribe_annual" : "la2.subscribe_monthly"),
                    action: purchaseSelected
                )
                .disabled(package == nil || busy || environment.purchases.isLoading)
                .accessibilityIdentifier("paywall.subscribe")
                if package != nil {
                    Label("paywall.app_store_billing", systemImage: "checkmark.shield.fill")
                        .appFont(.caption)
                        .foregroundStyle(ReaderPalette.dark.textSecondary)
                }
            }
        }
        .task {
            environment.analytics.record(.paywallResultShown)
            await loadPlans()
        }
        .onChange(of: environment.purchases.hasProEntitlement) { _, active in if active { completeUnlock() } }
        .onDisappear {
            recordDismissal()
            if let ticket = redemption, ticket.revision != environment.purchases.operationRevision {
                environment.purchases.abandonOfferRedemption(ticket)
                redemption = nil
            }
        }
        .modifier(PaywallOfferCodeSheet(isPresented: $redeemSheet, completion: finishRedemption))
        .onChange(of: redeemSheet) { _, presented in
            guard !presented, let ticket = redemption else { return }
            // Some legacy system dismissals only update the binding. Give
            // the transaction-bearing callback priority; otherwise verify
            // backend authority without assuming redemption.
            Task { @MainActor in
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                guard redemption == ticket, !redeemSheet else { return }
                finishRedemption(.dismissed)
            }
        }
        .interactiveDismissDisabled(busy)
        .accessibilityIdentifier("paywall.quota")
    }

    @ViewBuilder private var outcomeNotice: some View {
        switch environment.purchases.outcome {
        case .cancelled: Text("la2.cancelled").appFont(.subheadline)
        case .pending: Text("la2.pending").appFont(.subheadline)
        case .syncing: Text("la2.checking").appFont(.subheadline)
        default: EmptyView()
        }
    }

    private func recordDismissal() {
        guard !didDismiss, !didUnlock else { return }
        didDismiss = true
        environment.analytics.record(.paywallResultDismissed)
    }

    private func close() {
        guard !busy else { return }
        recordDismissal()
        dismiss()
    }

    private func completeUnlock() {
        guard attemptedUnlock, !didUnlock,
            attemptedRevision == environment.purchases.operationRevision,
            environment.purchases.hasProEntitlement
        else { return }
        didUnlock = true
        if environment.purchases.outcome != .confirmed {
            environment.analytics.record(restoring ? .purchaseResultRestoreConfirmed : .purchaseResultConfirmed)
        }
        environment.analytics.record(.paywallResultConfirmed)
        welcome = true
        AppHaptics.notification(.success)
    }

    private func finishWelcome() {
        guard welcome, didUnlock, !didDismiss, attemptedRevision == environment.purchases.operationRevision,
            environment.purchases.hasProEntitlement
        else { return }
        didDismiss = true
        onUnlocked()
        dismiss()
    }

    private func finishPreviewWelcome() {
        guard localStorePreview, previewStage == .previewWelcome else { return }
        // The confirmation was a local simulation only. No real entitlement,
        // unlock callback, backend write, or subscription success signal.
        close()
    }

    private func redeemOfferCode() {
        guard !busy, !localStorePreview, let ticket = environment.purchases.beginOfferRedemption() else { return }
        attemptedRevision = ticket.revision
        attemptedUnlock = true
        restoring = true
        performingOperation = true
        redemption = ticket
        redeemSheet = true
    }

    private func finishRedemption(_ result: PurchaseManager.RedemptionResult) {
        guard let ticket = redemption else { return }
        redemption = nil
        Task { @MainActor in
            defer { performingOperation = false }
            if await environment.purchases.finishOfferRedemption(ticket, result: result) { completeUnlock() }
        }
    }

    private func loadPlans() async {
        let previousSelection = selected
        if localStorePreview {
            selected = previousSelection ?? "local-preview-annual"
            return
        }
        await environment.purchases.loadOffering()
        let packages = displayedPackages
        selected =
            packages.first(where: { $0.identifier == previousSelection })?.identifier
            ?? packages.first(where: { $0.packageType == .annual })?.identifier
            ?? packages.first(where: { $0.packageType == .monthly })?.identifier
        let available = !packages.isEmpty
        if reportedAvailability.insert(available).inserted {
            environment.analytics.record(available ? .paywallResultAvailable : .paywallResultUnavailable)
        }
        environment.analytics.flush()
    }

    private var orderedPackages: [Package] {
        displayedPackages.sorted { $0.packageType == .annual && $1.packageType != .annual }
    }

    private func localizedMonthlyEquivalent(for package: Package) -> String? {
        PaywallPricing.localizedAnnualMonthlyEquivalent(
            annualPrice: package.storeProduct.price,
            sdkLocalizedPrice: package.storeProduct.localizedPricePerMonth,
            priceFormatter: package.storeProduct.priceFormatter
        )
    }

    private func offerRow(_ option: Package) -> some View {
        let annual = option.packageType == .annual
        let charge = option.storeProduct.localizedPriceString
        return PaywallPlanOption(
            annual: annual,
            isSelected: selected == option.identifier,
            price: annual ? localizedMonthlyEquivalent(for: option) : charge,
            savingsPercent: annualSavingsPercent,
            annualTotal: annual ? charge : nil,
            enabled: !busy, planID: option.identifier
        ) {
            selected = option.identifier
            environment.analytics.record(annual ? .paywallResultSelectedAnnual : .paywallResultSelectedMonthly)
        }
    }

    private func purchaseSelected() {
        guard let package, !busy, !environment.purchases.isLoading,
            !environment.purchases.hasProEntitlement
        else { return }
        attemptedRevision = environment.purchases.operationRevision
        attemptedUnlock = true
        restoring = false
        performingOperation = true
        environment.analytics.record(.paywallResultPurchaseStarted)
        Task {
            defer { performingOperation = false }
            // Let the plate settle before Apple's own confirmation surface arrives.
            if !reduceMotion { try? await Task.sleep(for: .milliseconds(420)) }
            guard attemptedRevision == environment.purchases.operationRevision else { return }
            if await environment.purchases.purchase(package) { completeUnlock() }
        }
    }

    private func restorePurchases() {
        guard !busy, !localStorePreview else { return }
        attemptedRevision = environment.purchases.operationRevision
        attemptedUnlock = true
        restoring = true
        performingOperation = true
        Task {
            defer { performingOperation = false }
            if await environment.purchases.restore() { completeUnlock() }
        }
    }
}

// StoreKit owns entry and redemption. iOS 27 provides the transaction result;
// older systems report sheet completion only, never purchase confirmation.
private struct PaywallOfferCodeSheet: ViewModifier {
    @Binding var isPresented: Bool
    let completion: (PurchaseManager.RedemptionResult) -> Void

    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 27.0, *) {
            content.offerCodeRedemption(options: [], isPresented: $isPresented) { result in
                switch result {
                case .success(.verified(let transaction)):
                    completion(.verified(productID: transaction.productID))
                case .success(.unverified(_, _)): completion(.failed)
                case .failure(let error): completion(Self.failure(error))
                }
            }
        } else {
            content.offerCodeRedemption(isPresented: $isPresented) { result in
                switch result {
                case .success: completion(.dismissed)
                case .failure(let error): completion(Self.failure(error))
                }
            }
        }
    }

    private static func failure(_ error: Error) -> PurchaseManager.RedemptionResult {
        if case StoreKitError.userCancelled = error { return .cancelled }
        return .failed
    }
}

private struct PaywallDividerWidthKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

extension EnvironmentValues {
    fileprivate var paywallDividerWidth: CGFloat? {
        get { self[PaywallDividerWidthKey.self] }
        set { self[PaywallDividerWidthKey.self] = newValue }
    }
}

private struct PaywallAccentKey: EnvironmentKey {
    static let defaultValue = PaywallAccent.color(for: .original)
}
extension EnvironmentValues {
    var paywallAccent: Color {
        get { self[PaywallAccentKey.self] }
        set { self[PaywallAccentKey.self] = newValue }
    }
}
private struct PaywallSharedSelection: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    fileprivate var paywallSharedSelection: Bool {
        get { self[PaywallSharedSelection.self] }
        set { self[PaywallSharedSelection.self] = newValue }
    }
}

// Opening timing mirrors the reference's plate-first hierarchy without
// replacing any purchase UI, running a layout animation, or delaying checkout.
enum PaywallOpeningMotion {
    static let duration = 1.65

    static func phase(_ elapsed: Double, from start: Double, to end: Double) -> Double {
        let t = min(1, max(0, (elapsed - start) / (end - start)))
        return t * t * (3 - 2 * t)
    }

    static func appear(_ elapsed: Double) -> Double { phase(elapsed, from: 0, to: 0.24) }
    static func dock(_ elapsed: Double) -> Double { phase(elapsed, from: 0.55, to: 0.94) }
    static func plans(_ elapsed: Double) -> Double { phase(elapsed, from: 0.82, to: 1.18) }
    static func features(_ elapsed: Double) -> Double { phase(elapsed, from: 0.96, to: 1.30) }
    static func footer(_ elapsed: Double) -> Double { phase(elapsed, from: 0.88, to: 1.24) }
    static func ribbon(_ elapsed: Double) -> Double { phase(elapsed, from: 1.08, to: duration) }
}

private struct PaywallOpeningKey: EnvironmentKey {
    static let defaultValue: Double = PaywallOpeningMotion.duration
}
private struct PaywallHeroTravelKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}
extension EnvironmentValues {
    fileprivate var paywallOpeningTime: Double {
        get { self[PaywallOpeningKey.self] }
        set { self[PaywallOpeningKey.self] = newValue }
    }
    fileprivate var paywallHeroTravel: CGFloat {
        get { self[PaywallHeroTravelKey.self] }
        set { self[PaywallHeroTravelKey.self] = newValue }
    }
}

enum PaywallCheckoutStage: Hashable {
    case plans, contactingStore, confirming, welcome, previewStore, previewWelcome
    var centered: Bool { self != .plans }
    var preview: Bool { self == .previewStore || self == .previewWelcome }
    var successful: Bool { self == .welcome || self == .previewWelcome }
}

private struct PaywallCheckoutStageKey: EnvironmentKey {
    static let defaultValue: PaywallCheckoutStage = .plans
}
extension EnvironmentValues {
    fileprivate var paywallCheckoutStage: PaywallCheckoutStage {
        get { self[PaywallCheckoutStageKey.self] }
        set { self[PaywallCheckoutStageKey.self] = newValue }
    }
}

struct PlusPaywallLayout<Header: View, Content: View, Footer: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var elapsed: Double = 0
    @Namespace private var plateTransition
    let onClose: () -> Void
    var initialScrollAnchor: UnitPoint = .top
    var accent = PaywallAccent.color(for: .original)
    var checkoutStage: PaywallCheckoutStage = .plans
    var onWelcomeContinue: () -> Void = {}
    var onPreviewSuccess: () -> Void = {}
    var onPreviewCancel: () -> Void = {}
    var onPreviewContinue: () -> Void = {}
    @ViewBuilder let header: Header
    @ViewBuilder let content: Content
    @ViewBuilder let footer: Footer

    private var animateOpening: Bool {
        !reduceMotion && !voiceOver && !ProcessInfo.processInfo.isLowPowerModeEnabled && initialScrollAnchor == .top
    }
    private var openingTime: Double {
        animateOpening ? elapsed : PaywallOpeningMotion.duration
    }

    var body: some View {
        GeometryReader { proxy in
            let top = proxy.safeAreaInsets.top
            let fullHeight = proxy.size.height + top + proxy.safeAreaInsets.bottom
            ZStack(alignment: .topTrailing) {
                scrollContent(topInset: top)
                    .environment(\.paywallDividerWidth, proxy.size.width)
                    .environment(\.paywallOpeningTime, openingTime)
                    .environment(\.paywallHeroTravel, max(0, fullHeight / 2 - (top + 18 + 104)))
                    .opacity(checkoutStage.centered ? 0 : 1)
                    .allowsHitTesting(!checkoutStage.centered)
                    .accessibilityHidden(checkoutStage.centered)
                closeControl
                    .padding(.trailing, Theme.Spacing.lg)
                    .padding(.top, 4)
                    .opacity(checkoutStage.centered ? 0 : 1)
                    .allowsHitTesting(!checkoutStage.centered)
                    .accessibilityHidden(checkoutStage.centered)
                    .zIndex(2)
                if checkoutStage.centered {
                    checkoutContent
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .zIndex(3)
                        .transition(.opacity)
                }
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.57, dampingFraction: 0.88), value: checkoutStage.centered)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.26), value: checkoutStage)
        .background(Color.black.ignoresSafeArea())
        .task(id: animateOpening) {
            guard animateOpening, elapsed < PaywallOpeningMotion.duration else {
                elapsed = PaywallOpeningMotion.duration
                return
            }
            let start = Date()
            while !Task.isCancelled {
                elapsed = min(PaywallOpeningMotion.duration, Date().timeIntervalSince(start))
                if elapsed >= PaywallOpeningMotion.duration { break }
                do { try await Task.sleep(for: .milliseconds(16)) } catch { break }
            }
        }
    }

    private func scrollContent(topInset: CGFloat) -> some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.xl) {
                Group {
                    if checkoutStage.centered {
                        header.hidden().accessibilityHidden(true)
                    } else {
                        header.matchedGeometryEffect(id: "plus.plate", in: plateTransition)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, topInset + 18)
                .zIndex(1)
                VStack(spacing: Theme.Spacing.xl) {
                    content
                }
                .opacity(PaywallOpeningMotion.plans(openingTime))
                .offset(y: (1 - PaywallOpeningMotion.plans(openingTime)) * 10)
                .allowsHitTesting(!checkoutStage.centered && PaywallOpeningMotion.plans(openingTime) > 0.5)
                .accessibilityHidden(checkoutStage.centered || PaywallOpeningMotion.plans(openingTime) <= 0.5)
                .frame(maxWidth: 480)
                .padding(.horizontal, Theme.Spacing.lg)
            }
            .padding(.bottom, Theme.Spacing.xl)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(initialScrollAnchor)
        .scrollIndicators(.hidden)
        .sheetTopEdgeBlur(height: topInset + 26)
        .ignoresSafeArea(.container, edges: .top)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: Theme.Spacing.sm) {
                if checkoutStage.centered {
                    // Keep the inset geometry while removing old purchase
                    // controls from hit testing and accessibility.
                    footer.hidden().accessibilityHidden(true).allowsHitTesting(false)
                } else {
                    footer
                }
            }
            .opacity(PaywallOpeningMotion.footer(openingTime))
            .offset(y: (1 - PaywallOpeningMotion.footer(openingTime)) * 10)
            .allowsHitTesting(!checkoutStage.centered && PaywallOpeningMotion.footer(openingTime) > 0.5)
            .accessibilityHidden(checkoutStage.centered || PaywallOpeningMotion.footer(openingTime) <= 0.5)
            .frame(maxWidth: 480)
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.vertical, Theme.Spacing.md)
            .frame(maxWidth: .infinity)
            .background {
                LinearGradient(
                    colors: [.black.opacity(0), .black, .black],
                    startPoint: .top, endPoint: .bottom
                )
                .padding(.top, -24)
                .ignoresSafeArea(edges: .bottom)
            }
        }
        .foregroundStyle(ReaderPalette.dark.textPrimary)
        .tint(ReaderPalette.dark.interactive)
        .background(Color.black.ignoresSafeArea())
        .environment(\.paywallAccent, accent)
        .environment(\.readerPalette, ReaderPalette.dark)
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
    }
    @Environment(\.dynamicTypeSize) private var typeSize

    private var checkoutContent: some View {
        Group {
            if typeSize.isAccessibilitySize {
                ScrollView {
                    VStack(spacing: Theme.Spacing.lg) {
                        checkoutPlate
                        checkoutStatus
                        checkoutActions
                    }
                    .padding(.vertical, Theme.Spacing.xl)
                }
            } else {
                GeometryReader { proxy in
                    let center = proxy.size.height * 0.48
                    ZStack(alignment: .top) {
                        checkoutPlate
                            .position(x: proxy.size.width / 2, y: center)
                        checkoutStatus
                            .frame(maxWidth: .infinity)
                            .padding(.top, center + 110)
                        checkoutActions
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                            .padding(.bottom, Theme.Spacing.md)
                    }
                }
            }
        }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
    }

    private var checkoutPlate: some View {
        header
            .environment(\.paywallCheckoutStage, checkoutStage)
            .environment(\.paywallAccent, accent)
            .environment(\.paywallOpeningTime, PaywallOpeningMotion.duration)
            .environment(\.paywallHeroTravel, 0)
            .matchedGeometryEffect(id: "plus.plate", in: plateTransition)
    }

    private var checkoutStatus: some View {
        VStack(spacing: Theme.Spacing.sm) {
            if checkoutStage.successful {
                Text("Welcome to Hadithly+")
                    .appFont(.title2, weight: .semibold)
                Text("Thank you for supporting Hadithly.")
                    .appFont(.subheadline)
                    .foregroundStyle(ReaderPalette.dark.textSecondary)
                if checkoutStage.preview {
                    Text("Preview only. No subscription was changed.")
                        .appFont(.footnote)
                        .foregroundStyle(ReaderPalette.dark.textSecondary)
                }
            } else if checkoutStage.preview {
                Text("Preview only. No payment will be made.")
                    .appFont(.subheadline)
                    .foregroundStyle(ReaderPalette.dark.textSecondary)
            } else {
                ProgressView().tint(.white)
                Text(
                    LocalizedStringKey(
                        checkoutStage == .contactingStore
                            ? "Connecting to the App Store…" : "Confirming your subscription…")
                )
                .appFont(.subheadline)
                .foregroundStyle(ReaderPalette.dark.textSecondary)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, Theme.Spacing.lg)
        .accessibilityIdentifier("paywall.checkoutStatus")
        .id(checkoutStage)
        .transition(.opacity.combined(with: .offset(y: reduceMotion ? 0 : 6)))
    }

    @ViewBuilder private var checkoutActions: some View {
        if checkoutStage.successful {
            PlusPaywallCTA(title: "la2.continue", action: checkoutStage.preview ? onPreviewContinue : onWelcomeContinue)
                .accessibilityIdentifier("paywall.welcomeContinue")
                .padding(.horizontal, Theme.Spacing.lg)
        } else if checkoutStage.preview {
            VStack(spacing: Theme.Spacing.md) {
                PlusPaywallCTA(title: "Preview success", action: onPreviewSuccess)
                    .accessibilityIdentifier("paywall.previewSuccess")
                Button("Back to plans", action: onPreviewCancel)
                    .buttonStyle(.plain)
                    .frame(minHeight: 44)
            }
            .padding(.horizontal, Theme.Spacing.lg)
        }
    }

    private var closeControl: some View {
        Button(action: onClose) {
            let icon = Image(systemName: "xmark")
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 44, height: 44)
            if #available(iOS 26, *) {
                icon.glassEffect(.regular.interactive(), in: Circle())
            } else {
                icon.background(.ultraThinMaterial, in: Circle())
            }
        }
        .buttonStyle(QuietPressStyle())
        .foregroundStyle(ReaderPalette.dark.textPrimary)
        .preferredColorScheme(.dark)
        .opacity(PaywallOpeningMotion.plans(openingTime))
        .allowsHitTesting(PaywallOpeningMotion.plans(openingTime) > 0.35)
        .accessibilityHidden(PaywallOpeningMotion.plans(openingTime) <= 0.35)
        .accessibilityLabel("la2.close")
        .accessibilityIdentifier("paywall.close")
    }

}

struct PlusPaywallCTA: View {
    @Environment(\.isEnabled) private var enabled
    let title: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .appFont(.headline, weight: .semibold)
                .foregroundStyle(.black)
                .multilineTextAlignment(.center)
                .padding(.horizontal, Theme.Spacing.lg)
                .padding(.vertical, Theme.Spacing.md)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(enabled ? Color.white : Color.white.opacity(0.42), in: Capsule())
        }
        .buttonStyle(QuietPressStyle())
    }
}

struct PaywallHeading: View {
    @Environment(\.paywallAccent) private var accent
    @Environment(\.paywallOpeningTime) private var openingTime
    @Environment(\.paywallHeroTravel) private var heroTravel
    @Environment(\.paywallCheckoutStage) private var checkoutStage
    var showsQuotaExhausted = true

    var body: some View {
        VStack(spacing: Theme.Spacing.md) {
            ZStack {
                HadithlyPlusPlateHero(
                    ribbonColor: accent,
                    ribbonReveal: checkoutStage.centered ? 0 : PaywallOpeningMotion.ribbon(openingTime)
                )
                .frame(maxWidth: .infinity)
                .frame(height: 208)
                .scaleEffect(0.76 + 0.24 * PaywallOpeningMotion.appear(openingTime))
                .opacity(PaywallOpeningMotion.appear(openingTime))
                .offset(y: heroTravel * (1 - PaywallOpeningMotion.dock(openingTime)))
                .accessibilityHidden(true)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: "Hadithly+"))
            .accessibilityAddTraits(.isHeader)
            if showsQuotaExhausted && !checkoutStage.centered {
                Text("q1.quota_exhausted")
                    .appFont(.subheadline)
                    .foregroundStyle(ReaderPalette.dark.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 480)
                    .padding(.horizontal, Theme.Spacing.lg)
                    .accessibilityIdentifier("paywall.quotaReason")
                    .opacity(PaywallOpeningMotion.plans(openingTime))
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct PaywallFeatures: View {
    @Environment(\.paywallOpeningTime) private var openingTime
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.paywallDividerWidth) private var dividerWidth
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var translationExpanded: Bool

    init(initiallyExpanded: Bool = false) {
        _translationExpanded = State(initialValue: initiallyExpanded)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            featureDivider
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                feature("la2.more_translations", symbol: "character.book.closed", disclosure: $translationExpanded) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                        Grid(
                            alignment: .leading, horizontalSpacing: Theme.Spacing.md, verticalSpacing: Theme.Spacing.sm
                        ) {
                            allowance(Text("Free"), count: 5)
                            allowance(Text(verbatim: "Hadithly+"), count: 100)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text("la2.allowance")
                        if translationExpanded {
                            Text("paywall.translation_scope")
                                .transition(reduceMotion ? .identity : .opacity)
                        }
                    }
                }
                Divider().overlay(ReaderPalette.dark.divider)
                feature("paywall.custom_appearance", symbol: "square.grid.2x2") {
                    Text("paywall.custom_appearance_detail")
                }
                Divider().overlay(ReaderPalette.dark.divider)
                feature("paywall.same_account", symbol: "iphone.and.arrow.forward") {
                    Text("q2.devices")
                }
                Divider().overlay(ReaderPalette.dark.divider)
                feature("paywall.support_development", symbol: "heart") {
                    Text("la2.reading_free")
                }
            }
            .padding(Theme.Spacing.lg)
            .background(ReaderPalette.dark.surface, in: Theme.Shape.panel)
        }
        .opacity(PaywallOpeningMotion.features(openingTime))
        .offset(y: (1 - PaywallOpeningMotion.features(openingTime)) * 8)
    }

    private var featureDivider: some View {
        let title = Text("paywall.features").appFont(.headline, weight: .bold)
            .multilineTextAlignment(.center)
        let titleWidth = dividerWidth.map { min($0 * 0.46, 240) }
        // The clear title reserves only the normal content width. The
        // full-bleed stripe is an overlay, not a wider layout child.
        return
            title
            .frame(maxWidth: titleWidth)
            .hidden()
            .accessibilityHidden(true)
            .frame(maxWidth: .infinity, minHeight: 24)
            .overlay {
                HStack(spacing: Theme.Spacing.md) {
                    ticks
                    title.frame(maxWidth: titleWidth)
                        .accessibilityAddTraits(.isHeader)
                        .layoutPriority(1)
                    ticks
                }
                .frame(width: dividerWidth)
            }
    }

    private var ticks: some View {
        Canvas { context, bounds in
            for index in 0...Int(max(0, bounds.width) / 5) {
                context.fill(
                    Path(CGRect(x: CGFloat(index) * 5, y: 2, width: 2, height: max(0, bounds.height - 4))),
                    with: .color(.white.opacity(0.10)))
            }
        }
        .frame(height: 24)
        .accessibilityHidden(true)
    }

    private func feature<Detail: View>(
        _ title: LocalizedStringKey, symbol: String, disclosure: Binding<Bool>? = nil,
        @ViewBuilder detail: () -> Detail
    ) -> some View {
        HStack(alignment: .top, spacing: Theme.Spacing.md) {
            Image(systemName: symbol)
                .font(.body.weight(.medium))
                .frame(width: 24)
                .padding(.top, 2)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                if let disclosure {
                    Button {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                            disclosure.wrappedValue.toggle()
                        }
                    } label: {
                        HStack(spacing: Theme.Spacing.sm) {
                            Text(title).appFont(.subheadline, weight: .semibold)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.down")
                                .font(.caption.weight(.medium))
                                .rotationEffect(.degrees(disclosure.wrappedValue ? 180 : 0))
                                .foregroundStyle(ReaderPalette.dark.textSecondary)
                                .accessibilityHidden(true)
                        }
                        .frame(minHeight: 32)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(
                        Text(disclosure.wrappedValue ? "paywall.details_expanded" : "paywall.details_collapsed")
                    )
                    .accessibilityIdentifier("paywall.translationDetails")
                } else {
                    Text(title).appFont(.subheadline, weight: .semibold)
                }
                detail()
                    .appFont(.footnote)
                    .foregroundStyle(ReaderPalette.dark.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func allowance(_ title: Text, count: Int) -> some View {
        GridRow {
            title.appFont(.subheadline, weight: .medium)
                .gridColumnAlignment(.leading)
            if !size.isAccessibilitySize {
                GeometryReader { geometry in
                    Capsule().fill(ReaderPalette.dark.divider)
                        .overlay(alignment: .leading) {
                            Capsule().fill(ReaderPalette.dark.interactive)
                                .frame(width: geometry.size.width * CGFloat(count) / 100)
                        }
                }
                .frame(height: 5)
                .accessibilityHidden(true)
            }
            Text(count.formatted(.number.locale(locale)))
                .appFont(.subheadline, weight: .semibold, monospacedDigits: true)
                .gridColumnAlignment(.leading)
        }
        .foregroundStyle(ReaderPalette.dark.textPrimary)
    }
}

struct PaywallLegalActions: View {
    let terms: URL?
    let privacy: URL?
    var restoreDisabled = false
    var redeemDisabled = true
    var redeem: () -> Void = {}
    let restore: () -> Void

    var body: some View {
        VStack(spacing: Theme.Spacing.sm) {
            if terms != nil || privacy != nil {
                VStack(alignment: .leading, spacing: 2) {
                    if terms != nil && privacy != nil { Text("paywall.agreement") }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 14) { legalLinks }
                        VStack(alignment: .leading, spacing: 0) { legalLinks }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            action("Redeem code", enabled: !redeemDisabled, identifier: "paywall.redeem", perform: redeem)
            action("la2.restore", enabled: !restoreDisabled, identifier: "paywall.restore", perform: restore)
        }
        .appFont(.footnote, weight: .medium)
        .foregroundStyle(ReaderPalette.dark.textSecondary)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var legalLinks: some View {
        if let terms { Link("Terms of Use", destination: terms).frame(minHeight: 44) }
        if let privacy { Link("Privacy Policy", destination: privacy).frame(minHeight: 44) }
    }

    private func action(_ title: LocalizedStringKey, enabled: Bool, identifier: String, perform: @escaping () -> Void)
        -> some View
    {
        Button(action: perform) {
            Text(title).appFont(.subheadline, weight: .semibold)
                .foregroundStyle(ReaderPalette.dark.textPrimary.opacity(enabled ? 1 : 0.45))
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(ReaderPalette.dark.surface, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityIdentifier(identifier)
    }
}

struct PaywallRenewalNotice: View {
    @Environment(\.paywallDividerWidth) private var dividerWidth

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Color.clear.frame(height: 30)
                .overlay {
                    Canvas { context, bounds in
                        for index in 0...Int(max(0, bounds.width) / 5) {
                            context.fill(
                                Path(CGRect(x: CGFloat(index) * 5, y: 1, width: 2, height: max(0, bounds.height - 2))),
                                with: .color(.white.opacity(0.10)))
                        }
                    }
                    .frame(width: dividerWidth, height: 30)
                }
                .accessibilityHidden(true)
            Text("paywall.billing_notice")
            Text("paywall.renewal_detail")
        }
        .appFont(.footnote)
        .foregroundStyle(ReaderPalette.dark.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct PaywallPlanBounds: PreferenceKey {
    static var defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { _, next in next }
    }
}

private struct PaywallSelectionPlate: View {
    @Environment(\.paywallAccent) private var accent
    var body: some View {
        Theme.Shape.panel.fill(Color(white: 0.10))
            .overlay {
                GeometryReader { proxy in
                    RadialGradient(
                        stops: [
                            .init(color: accent.opacity(0.98), location: 0),
                            .init(color: accent.opacity(0.90), location: 0.40),
                            .init(color: accent.opacity(0.35), location: 0.76),
                            .init(color: .clear, location: 1),
                        ], center: UnitPoint(x: 0.65, y: 0.38), startRadius: 0,
                        endRadius: max(proxy.size.width * 0.61, proxy.size.height * 1.8))
                }
                .overlay {
                    LinearGradient(
                        colors: [.white.opacity(0.13), .clear, .black.opacity(0.16)],
                        startPoint: .top, endPoint: .bottom)
                }
                .clipShape(Theme.Shape.panel)
            }
            .overlay {
                Theme.Shape.panel.strokeBorder(.white.opacity(0.21), lineWidth: 1)
            }
    }
}

/// Shared moving surface behind stable labels, prices and controls.
struct PaywallPlanSelectionGroup<Content: View>: View {
    let selectedID: String?
    @ViewBuilder let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        VStack(spacing: Theme.Spacing.md) { content }
            .environment(\.paywallSharedSelection, true)
            .backgroundPreferenceValue(PaywallPlanBounds.self) { anchors in
                GeometryReader { geometry in
                    ZStack(alignment: .topLeading) {
                        ForEach(anchors.keys.sorted(), id: \.self) { id in
                            if let anchor = anchors[id] {
                                let rect = geometry[anchor]
                                Theme.Shape.panel.fill(
                                    LinearGradient(
                                        colors: [Color(white: 0.145), Color(white: 0.105)], startPoint: .top,
                                        endPoint: .bottom)
                                )
                                .overlay { Theme.Shape.panel.strokeBorder(.white.opacity(0.11), lineWidth: 1) }
                                .frame(width: rect.width, height: rect.height)
                                .position(x: rect.midX, y: rect.midY)
                            }
                        }
                        if let selectedID, let anchor = anchors[selectedID] {
                            let rect = geometry[anchor]
                            PaywallSelectionPlate()
                                .frame(width: rect.width, height: rect.height)
                                .position(x: rect.midX, y: rect.midY)
                                .animation(reduced ? nil : .easeInOut(duration: 0.27), value: rect)
                        }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
    }
}

struct PaywallPlanOption: View {
    let annual: Bool
    let isSelected: Bool
    let price: String?
    let savingsPercent: Int?
    var annualTotal: String?
    var enabled = true
    var planID: String? = nil
    var previewSelectable = false
    let onSelect: () -> Void
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.paywallSharedSelection) private var sharedSelection

    var body: some View {
        Button(action: onSelect) {
            Group {
                if typeSize.isAccessibilitySize {
                    stackedContent
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .center, spacing: Theme.Spacing.md) {
                            description.fixedSize(horizontal: true, vertical: false)
                            Spacer(minLength: 0)
                            rate.fixedSize(horizontal: true, vertical: false)
                            selectionIndicator
                        }
                        stackedContent
                    }
                }
            }
            .padding(Theme.Spacing.lg)
            .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
            .foregroundStyle(ReaderPalette.dark.textPrimary)
            .background {
                if !sharedSelection {
                    if isSelected {
                        PaywallSelectionPlate()
                    } else {
                        Theme.Shape.panel.fill(ReaderPalette.dark.surface)
                            .overlay { Theme.Shape.panel.strokeBorder(.white.opacity(0.09), lineWidth: 1) }
                    }
                }
            }
            .contentShape(Theme.Shape.panel)
        }
        .anchorPreference(key: PaywallPlanBounds.self, value: .bounds) {
            [planID ?? (annual ? "annual" : "monthly"): $0]
        }
        .buttonStyle(QuietPressStyle())
        .disabled(
            !enabled || (!previewSelectable && !PaywallPricing.hasLocalizedCharge((annual ? annualTotal : price) ?? ""))
        )
        .animation(reduced ? nil : .easeOut(duration: 0.18), value: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(annual ? "paywall.annual" : "paywall.monthly")
    }

    private var stackedContent: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.md) {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                description
                rate
            }
            Spacer(minLength: 0)
            selectionIndicator
        }
    }

    private var selectionIndicator: some View {
        ZStack {
            Image(systemName: "circle").foregroundStyle(Color.white.opacity(0.32))
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.white)
                .opacity(isSelected ? 1 : 0)
        }
        .font(.title3)
        .accessibilityHidden(true)
    }

    private var description: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Spacing.sm) { planTitle }.fixedSize()
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) { planTitle }
            }
            if annual, price != nil, annualTotal != nil {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Theme.Spacing.xs) { equivalent }.fixedSize()
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) { equivalent }
                }
                .appFont(.caption)
                .foregroundStyle(Color.white.opacity(0.97))
            }
        }
    }

    @ViewBuilder private var equivalent: some View {
        if let price {
            Text(price).monospacedDigit()
            Text("q2.per_month")
        }
    }

    @ViewBuilder private var planTitle: some View {
        Text(LocalizedStringKey(annual ? "la2.annual" : "la2.monthly"))
            .appFont(.headline)
        if annual, let savings = savingsPercent {
            Text(String(format: AppLocalization.string("q2.savings_percent", locale: locale), locale: locale, savings))
                .appFont(.caption, weight: .semibold)
                .padding(.horizontal, Theme.Spacing.sm)
                .padding(.vertical, Theme.Spacing.xs)
                .background(.black.opacity(0.16), in: Capsule())
        }
    }

    @ViewBuilder private var rate: some View {
        if let charge = annual ? annualTotal : price {
            VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: Theme.Spacing.xs) {
                Text(charge).appFont(.title3, weight: .semibold)
                    .monospacedDigit()
                Text(LocalizedStringKey(annual ? "q2.billed_yearly" : "q2.per_month"))
                    .appFont(.caption)
                    .foregroundStyle(Color.white.opacity(0.97))
            }
        } else if previewSelectable {
            Text("Store price unavailable").appFont(.caption).foregroundStyle(.white.opacity(0.86))
        }
    }
}
