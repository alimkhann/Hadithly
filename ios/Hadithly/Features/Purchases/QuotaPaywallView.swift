import RevenueCat
import SwiftUI

struct QuotaPaywallView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.readerPalette) private var palette
    @Environment(\.readerTheme) private var readerTheme
    @State private var selected: String?
    @State private var reportedAvailability: Set<Bool> = []
    @State private var attemptedRevision: Int?
    @State private var attemptedUnlock = false
    @State private var didUnlock = false
    @State private var restoring = false
    var isReaderSheet = false
    let onUnlocked: () -> Void

    private var paywallScheme: ColorScheme? {
        if isReaderSheet { return palette.isDark ? .dark : .light }
        return ReaderPalette.preferredColorScheme(for: readerTheme)
    }

    private var displayedPackages: [Package] {
        environment.purchases.packages.filter { option in
            option.packageType != .annual
                || PaywallPricing.hasLocalizedAnnualCharge(option.storeProduct.localizedPriceString)
        }
    }
    private var package: Package? { displayedPackages.first { $0.identifier == selected } }
    private var monthlyPackage: Package? { displayedPackages.first { $0.packageType == .monthly } }
    private var annualPackage: Package? { displayedPackages.first { $0.packageType == .annual } }
    private var annualSavingsPercent: Int? {
        guard let monthly = monthlyPackage?.storeProduct,
              let annual = annualPackage?.storeProduct else { return nil }
        return PaywallPricing.annualSavingsPercent(
            monthlyPrice: monthly.price,
            monthlyCurrencyCode: monthly.currencyCode,
            annualPrice: annual.price,
            annualCurrencyCode: annual.currencyCode
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.lg) {
                    PaywallHeading(showsQuotaExhausted: isReaderSheet)
                    if environment.purchases.isLoading { ProgressView() }
                    else if environment.purchases.hasProEntitlement {
                        Text("Hadithly Pro is active").appFont(.headline)
                    } else {
                        VStack(spacing: Theme.Spacing.sm) {
                            ForEach(orderedPackages, id: \.identifier) { option in
                                offerRow(option)
                            }
                        }
                        if let package {
                            OnboardingPrimaryButton(package.packageType == .annual ? "la2.subscribe_annual" : "la2.subscribe_monthly") {
                                attemptedRevision = environment.purchases.operationRevision; attemptedUnlock = true
                                environment.analytics.record(.paywallResultPurchaseStarted)
                                Task {
                                    if await environment.purchases.purchase(package) {
                                        completeUnlock()
                                    }
                                }
                            }.disabled(environment.purchases.isPurchasing).accessibilityIdentifier("paywall.subscribe")
                        }
                    }
                    if environment.purchases.isPurchasing {
                        HStack {
                            ProgressView()
                            Text("la2.checking")
                        }.appFont(.subheadline)
                    }
                    outcomeNotice
                    if environment.purchases.outcome != .pending && environment.purchases.outcome != .cancelled,
                       let message = environment.purchases.errorMessage {
                        RuntimeStatusNotice(source: message).appFont(.subheadline).foregroundStyle(
                            palette.textSecondary
                        ).multilineTextAlignment(.center)
                    }
                    if !environment.purchases.isLoading && displayedPackages.isEmpty {
                        Button("la2.retry") { Task { await loadPlans() } }
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("paywall.retryPlans")
                    }
                    if isReaderSheet {
                        Button("la2.keep_reading") {
                            environment.analytics.record(.paywallResultDismissed)
                            dismiss()
                        }
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("paywall.keepReading")
                    }
                    PaywallRenewalNotice()
                    Text("q2.devices").appFont(.footnote).foregroundStyle(palette.textSecondary).multilineTextAlignment(
                        .center)
                }.padding(Theme.Spacing.xl).foregroundStyle(palette.textPrimary)
            }
            .background {
                if !isReaderSheet { EntryArtworkBackdrop() }
            }
                .toolbar { ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu {
                        Button("la2.restore", action: restorePurchases)
                            .disabled(environment.purchases.isPurchasing)
                            .accessibilityIdentifier("paywall.restore")
                        if let url = environment.config.privacyPolicyURL {
                            Link("la2.privacy", destination: url)
                        }
                        if let url = environment.config.termsOfUseURL {
                            Link("la2.terms", destination: url)
                        }
                    } label: {
                        Label("q2.more", systemImage: "ellipsis")
                            .labelStyle(.iconOnly)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityIdentifier("paywall.more")
                    Button("la2.close") { environment.analytics.record(.paywallResultDismissed); dismiss() }.frame(minHeight: 44)
                } }
        }.task { environment.analytics.record(.paywallResultShown); await loadPlans() }
        .onChange(of: environment.purchases.hasProEntitlement) { _, active in if active { completeUnlock() } }
        .onDisappear { environment.analytics.record(.paywallResultDismissed) }
        .preferredColorScheme(paywallScheme)
        .interactiveDismissDisabled(environment.purchases.isPurchasing)
        .accessibilityIdentifier("paywall.quota")
    }
    @ViewBuilder private var outcomeNotice: some View {
        switch environment.purchases.outcome {
        case .cancelled: Text("la2.cancelled").appFont(.subheadline)
        case .pending: Text("la2.pending").appFont(.subheadline)
        case .syncing: Text("q2.wait").appFont(.subheadline)
        default: EmptyView()
        }
    }
    private func completeUnlock() {
        guard attemptedUnlock, !didUnlock, attemptedRevision == environment.purchases.operationRevision, environment.purchases.hasProEntitlement else { return }
        didUnlock = true
        if environment.purchases.outcome != .confirmed {
            environment.analytics.record(restoring ? .purchaseResultRestoreConfirmed : .purchaseResultConfirmed)
        }
        environment.analytics.record(.paywallResultConfirmed); onUnlocked(); dismiss()
    }
    private func loadPlans() async {
        let previousSelection = selected
        await environment.purchases.loadOffering()
        let packages = displayedPackages
        if !packages.isEmpty {
            selected = packages.first(where: { $0.identifier == previousSelection })?.identifier
                ?? packages.first(where: { $0.packageType == .annual })?.identifier
                ?? packages.first(where: { $0.packageType == .monthly })?.identifier
        }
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

    @ViewBuilder private func offerRow(_ option: Package) -> some View {
        let annual = option.packageType == .annual
        let charge = option.storeProduct.localizedPriceString
        PaywallPlanOption(
            annual: annual, isSelected: selected == option.identifier,
            price: annual ? localizedMonthlyEquivalent(for: option) : charge,
            savingsPercent: annualSavingsPercent, annualTotal: annual ? charge : nil,
            enabled: !environment.purchases.isPurchasing
        ) {
            selected = option.identifier
            environment.analytics.record(annual ? .paywallResultSelectedAnnual : .paywallResultSelectedMonthly)
        }
    }

    private func restorePurchases() {
        attemptedRevision = environment.purchases.operationRevision
        attemptedUnlock = true
        restoring = true
        Task { if await environment.purchases.restore() { completeUnlock() } }
    }
}

struct PaywallHeading: View {
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var size
    var showsQuotaExhausted = true

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text(verbatim: "Hadithly Pro")
                .appFont(.subheadline, weight: .semibold)
                .foregroundStyle(palette.textSecondary)
            Text("la2.more_translations")
                .appFont(.largeTitle, weight: .bold)
                .foregroundStyle(palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if showsQuotaExhausted {
                Text("q1.quota_exhausted")
                    .appFont(.subheadline)
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityIdentifier("paywall.quotaReason")
            }
            VStack(spacing: Theme.Spacing.md) {
                allowance(Text("Free"), count: 5)
                allowance(Text(verbatim: "Pro"), count: 100)
            }
            .padding(.vertical, Theme.Spacing.sm)
            .accessibilityElement(children: .contain)
            Text("la2.allowance")
                .appFont(.footnote)
                .foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func allowance(_ title: Text, count: Int) -> some View {
        HStack(spacing: Theme.Spacing.md) {
            title.appFont(.subheadline, weight: .medium)
                .frame(minWidth: 44, alignment: .leading)
            if !size.isAccessibilitySize {
                Canvas { context, bounds in
                    let step = bounds.width / 50
                    for index in 0..<50 {
                        let fraction = min(1, max(0, CGFloat(count - index * 2) / 2))
                        let rect = CGRect(x: CGFloat(index) * step, y: 0, width: step * 0.58, height: bounds.height)
                        let path = Path(roundedRect: rect, cornerRadius: step / 3)
                        context.fill(path, with: .color(palette.divider))
                        if fraction > 0 {
                            context.fill(path, with: .color(palette.interactive.opacity(fraction)))
                        }
                    }
                }
                .frame(height: 20)
                .flipsForRightToLeftLayoutDirection(true)
                .accessibilityHidden(true)
            } else {
                Spacer(minLength: 0)
            }
            Text(count.formatted(.number.locale(locale)))
                .appFont(.headline, monospacedDigits: true)
                .frame(minWidth: 40, alignment: .trailing)
        }
        .foregroundStyle(palette.textPrimary)
    }
}

struct PaywallRenewalNotice: View {
    @Environment(\.readerPalette) private var palette
    var body: some View {
        Text("la2.renewal").appFont(.footnote).foregroundStyle(palette.textSecondary)
            .multilineTextAlignment(.center).padding(Theme.Spacing.sm).frame(maxWidth: .infinity)
            .background(palette.background.opacity(0.94))
    }
}

struct PaywallPlanOption: View {
    let annual: Bool
    let isSelected: Bool
    let price: String?
    let savingsPercent: Int?
    var annualTotal: String?
    var enabled = true
    let onSelect: () -> Void
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduced

    private var foreground: Color { palette.textPrimary }

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Theme.Spacing.sm) { planTitle }.fixedSize()
                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) { planTitle }
                    }
                    if annual && (annualTotal == nil || price != nil) {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: Theme.Spacing.xs) { billing }.fixedSize()
                            VStack(alignment: .leading, spacing: Theme.Spacing.xs) { billing }
                        }
                        .appFont(.subheadline)
                    }
                    if typeSize.isAccessibilitySize { rate }
                }
                Spacer(minLength: 0)
                if !typeSize.isAccessibilitySize { rate }
            }
            .monospacedDigit()
            .foregroundStyle(foreground)
            .padding(Theme.Spacing.lg)
            .frame(maxWidth: .infinity, minHeight: 84, alignment: .leading)
            .insetPanel(palette, selected: isSelected)
            .contentShape(Theme.Shape.panel)
        }
        .buttonStyle(QuietPressStyle())
        .disabled(!enabled)
        .animation(reduced ? nil : .easeOut(duration: 0.15), value: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(annual ? "paywall.annual" : "paywall.monthly")
    }

    @ViewBuilder private var planTitle: some View {
        Text(LocalizedStringKey(annual ? "la2.annual" : "la2.monthly")).appFont(.headline)
        if annual, let savings = savingsPercent {
            Text(String(format: AppLocalization.string("q2.savings_percent", locale: locale), locale: locale, savings))
                .appFont(.caption, weight: .semibold)
                .padding(.horizontal, Theme.Spacing.sm)
                .padding(.vertical, Theme.Spacing.xs)
                .background(foreground.opacity(0.11), in: Capsule())
        }
    }

    @ViewBuilder private var billing: some View {
        if annualTotal != nil, let price { Text(price).monospacedDigit() }
        Text(LocalizedStringKey(annualTotal == nil ? "q2.billed_yearly" : "q2.per_month"))
    }

    @ViewBuilder private var rate: some View {
        if let charge = annualTotal ?? price {
            VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: Theme.Spacing.xs) {
                Text(charge).appFont(.title3, weight: .semibold)
                Text(LocalizedStringKey(annualTotal == nil ? "q2.per_month" : "q2.billed_yearly")).appFont(.caption)
            }
        }
    }
}
