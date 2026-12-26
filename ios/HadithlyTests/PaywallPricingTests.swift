import CoreGraphics
import XCTest

@testable import Hadithly

final class PaywallPricingTests: XCTestCase {
    func testAnnualChargeRemainsAvailableWithoutAMonthlyEquivalent() {
        XCTAssertTrue(PaywallPricing.hasLocalizedCharge("$24.99"))
        XCTAssertNil(
            PaywallPricing.localizedAnnualMonthlyEquivalent(
                annualPrice: Decimal(string: "24.99")!, sdkLocalizedPrice: nil, priceFormatter: nil
            ))
        XCTAssertFalse(PaywallPricing.hasLocalizedCharge(""))
        XCTAssertFalse(PaywallPricing.hasLocalizedCharge(" \n"))
    }

    func testMonthlyEquivalentUsesSDKPriceOrCurrencyFormatterFallback() {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .currency
        formatter.currencyCode = "USD"
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2

        XCTAssertEqual(PaywallPricing.localizedAnnualMonthlyEquivalent(
            annualPrice: Decimal(string: "24.99")!, sdkLocalizedPrice: "$2.08", priceFormatter: formatter
        ), "$2.08")
        XCTAssertEqual(PaywallPricing.localizedAnnualMonthlyEquivalent(
            annualPrice: Decimal(string: "24.99")!, sdkLocalizedPrice: nil, priceFormatter: formatter
        ), "$2.08")
        XCTAssertNil(PaywallPricing.localizedAnnualMonthlyEquivalent(
            annualPrice: Decimal(string: "24.99")!, sdkLocalizedPrice: nil, priceFormatter: nil
        ))
    }

    func testMissingMonthlyEquivalentDoesNotInventCurrencyOrRate() {
        XCTAssertNil(
            PaywallPricing.localizedAnnualMonthlyEquivalent(
                annualPrice: Decimal(string: "24.99")!, sdkLocalizedPrice: " \n", priceFormatter: nil
            ))
        XCTAssertNil(
            PaywallPricing.localizedAnnualMonthlyEquivalent(
                annualPrice: -1, sdkLocalizedPrice: "$0.08", priceFormatter: nil
            ))
        XCTAssertTrue(PaywallPricing.hasLocalizedCharge("₸1,490"))
        XCTAssertFalse(PaywallPricing.hasLocalizedCharge(" \n"))
    }

    func testAnnualSavingsUsesActualTwelveMonthlyPeriods() {
        XCTAssertEqual(
            PaywallPricing.annualSavingsPercent(
                monthlyPrice: Decimal(string: "2.99")!, monthlyCurrencyCode: "USD",
                annualPrice: Decimal(string: "24.99")!, annualCurrencyCode: "USD"
            ), 30)
    }

    func testNoSavingsOrMixedCurrenciesDoNotProduceBadge() {
        XCTAssertNil(PaywallPricing.annualSavingsPercent(
            monthlyPrice: Decimal(string: "2.99")!, monthlyCurrencyCode: "USD",
            annualPrice: Decimal(string: "35.88")!, annualCurrencyCode: "USD"
        ))
        XCTAssertNil(PaywallPricing.annualSavingsPercent(
            monthlyPrice: Decimal(string: "2.99")!, monthlyCurrencyCode: "USD",
            annualPrice: Decimal(string: "24.99")!, annualCurrencyCode: "EUR"
        ))
        XCTAssertNil(PaywallPricing.annualSavingsPercent(
            monthlyPrice: 0, monthlyCurrencyCode: "USD",
            annualPrice: Decimal(string: "24.99")!, annualCurrencyCode: "USD"
        ))
        XCTAssertNil(
            PaywallPricing.annualSavingsPercent(
                monthlyPrice: Decimal(string: "2.99")!, monthlyCurrencyCode: "",
                annualPrice: Decimal(string: "24.99")!, annualCurrencyCode: ""
            ))
    }
}

final class PlateLightMotionTests: XCTestCase {
    func testTouchTracksBothAxesAndReturnsToTiltTarget() {
        let size = CGSize(width: 300, height: 150)
        let left = PlateLightMotion.touchTarget(at: .zero, size: size)
        let right = PlateLightMotion.touchTarget(at: CGPoint(x: 300, y: 150), size: size)
        XCTAssertEqual(left.x, -0.98, accuracy: 0.00001)
        XCTAssertEqual(right.x, 0.98, accuracy: 0.00001)
        XCTAssertEqual(left.y, -0.88, accuracy: 0.00001)
        XCTAssertEqual(right.y, 0.88, accuracy: 0.00001)
        var value = right
        for _ in 0..<120 { value = PlateLightMotion.approach(value, target: PlateLightMotion.neutral, delta: 1.0 / 30) }
        XCTAssertEqual(value.x, PlateLightMotion.neutral.x, accuracy: 0.001)
        XCTAssertEqual(value.y, PlateLightMotion.neutral.y, accuracy: 0.001)
    }
    func testSweepAndTiltStayBoundedWithoutChangingTheNeutralPose() {
        XCTAssertEqual(PlateLightMotion.sweep(0), PlateLightMotion.sweepOrigin)
        XCTAssertEqual(PlateLightMotion.sweep(1).x, PlateLightMotion.neutral.x, accuracy: 0.00001)
        let origin = CGPoint(x: 0.1, y: -0.2)
        XCTAssertEqual(PlateLightMotion.target(gravity: origin, baseline: origin), PlateLightMotion.neutral)
        let extreme = PlateLightMotion.target(gravity: CGPoint(x: 10, y: -10), baseline: .zero)
        XCTAssertEqual(extreme.x, 0.88, accuracy: 0.00001)
        XCTAssertEqual(extreme.y, -0.82, accuracy: 0.00001)
        var current = PlateLightMotion.neutral
        for _ in 0..<120 {
            let next = PlateLightMotion.approach(current, target: extreme, delta: 1.0 / 30)
            XCTAssertGreaterThanOrEqual(next.x, current.x)
            XCTAssertLessThanOrEqual(next.x, extreme.x)
            current = next
        }
        XCTAssertEqual(current.x, extreme.x, accuracy: 0.001)
    }
}

final class PaywallOpeningMotionTests: XCTestCase {
    func testPlateLeadsAndRibbonArrivesLastWithExactSettledState() {
        XCTAssertEqual(PaywallOpeningMotion.appear(0), 0)
        XCTAssertEqual(PaywallOpeningMotion.appear(0.24), 1)
        XCTAssertEqual(PaywallOpeningMotion.dock(0.55), 0)
        XCTAssertGreaterThan(PaywallOpeningMotion.dock(0.82), 0)
        XCTAssertEqual(PaywallOpeningMotion.plans(0.82), 0)
        XCTAssertGreaterThan(PaywallOpeningMotion.plans(0.94), 0)
        XCTAssertEqual(PaywallOpeningMotion.dock(0.94), 1, accuracy: 0.00001)
        XCTAssertEqual(PaywallOpeningMotion.ribbon(1.08), 0)
        let settled = PaywallOpeningMotion.duration
        XCTAssertEqual(PaywallOpeningMotion.plans(settled), 1)
        XCTAssertEqual(PaywallOpeningMotion.features(settled), 1)
        XCTAssertEqual(PaywallOpeningMotion.footer(settled), 1)
        XCTAssertEqual(PaywallOpeningMotion.ribbon(settled), 1)
    }
}
