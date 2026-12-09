import DistrictData
@testable import DistrictMac
import DistrictModel
import XCTest

/// The pure formatting behind the Analytics and Billing cards.
///
/// ⚠️ MAC ONLY: district-ios has no test for these, and they decide what a person reads
/// about a bill. Every expectation is the behaviour the iOS source documents (and Android
/// shares), not a Mac choice.
final class MacAnalyticsBillingFormatTests: XCTestCase {
    func test_MAC_FORMAT_1_durationsReadAsMinutesAndSeconds() {
        XCTAssertEqual(AnalyticsFormat.duration(seconds: 0), "0s")
        XCTAssertEqual(AnalyticsFormat.duration(seconds: 59), "59s")
        XCTAssertEqual(AnalyticsFormat.duration(seconds: 65), "1m 5s")
        // A negative figure is a server fault, not a negative call.
        XCTAssertEqual(AnalyticsFormat.duration(seconds: -4), "0s")
    }

    /// ⚠️ ONE DECIMAL WHEN THE SECOND IS ZERO, always a `.`, and a non-finite value is
    /// "Not metered", never "nan".
    func test_MAC_FORMAT_2_meteredAmountsMatchTheOtherClients() {
        XCTAssertEqual(AnalyticsFormat.amount(318.5), "318.5")
        XCTAssertEqual(AnalyticsFormat.amount(318.25), "318.25")
        XCTAssertEqual(AnalyticsFormat.amount(12), "12")
        XCTAssertEqual(AnalyticsFormat.amount(.nan), AnalyticsFormat.absent)
    }

    /// ⛔ nil WHEN NOTHING WAS METERED, which is not zero minutes.
    func test_MAC_FORMAT_3_aSumOfNothingMeteredIsAbsent() {
        XCTAssertNil(AnalyticsFormat.sumMetered(nil, nil))
        XCTAssertEqual(AnalyticsFormat.sumMetered(nil, 2.5, .infinity, 1), 3.5)
    }

    func test_MAC_FORMAT_4_aQuietSeriesPlotsFlatRatherThanDividingByZero() {
        XCTAssertEqual(AnalyticsFormat.normalized([0, nil, 0]), [0, 0, 0])
        XCTAssertEqual(AnalyticsFormat.normalized([2, nil, 4, -1]), [0.5, 0, 1, 0])
    }

    func test_MAC_FORMAT_5_monthLabelsAndTheirFallbacks() {
        XCTAssertEqual(AnalyticsFormat.monthLabel("2026-09"), "Sep 2026")
        XCTAssertEqual(AnalyticsFormat.monthLabel("2026-13"), "2026-13")
        XCTAssertEqual(AnalyticsFormat.monthLabel("September"), "September")
    }

    func test_MAC_FORMAT_6_hexColoursAcceptShortFormsAndRefuseJunk() {
        XCTAssertNotNil(AnalyticsFormat.hexColor("#0E1C1F"))
        XCTAssertNotNil(AnalyticsFormat.hexColor("abc"))
        XCTAssertNil(AnalyticsFormat.hexColor("#12345"))
        XCTAssertNil(AnalyticsFormat.hexColor("zzzzzz"))
    }

    /// ⚠️ THE CORE'S `BillingMoneyFormat` SINCE 7.0.0-beta.3, which carries the "$" the catalog
    /// sentences used to place: the same English, glyph included.
    func test_MAC_FORMAT_7_moneyIsCentsWithoutFloatingPoint() {
        XCTAssertEqual(BillingMoneyFormat.price(cents: 0, currency: nil), "$0.00")
        XCTAssertEqual(BillingMoneyFormat.price(cents: 2505, currency: "cad"), "$25.05")
        XCTAssertEqual(BillingMoneyFormat.price(cents: -199, currency: nil), "$-1.99")
        // ⚠️ `Int.min` must not trap (the remainder is taken before `magnitude`).
        XCTAssertFalse(BillingMoneyFormat.price(cents: Int.min, currency: nil).isEmpty)
    }

    func test_MAC_FORMAT_8_theMeterIsClampedAndNeverInventsAnAllowance() {
        XCTAssertEqual(BillingFormat.meterFraction(used: 50, included: 100), 0.5)
        XCTAssertEqual(BillingFormat.meterFraction(used: 500, included: 100), 1)
        XCTAssertEqual(BillingFormat.meterFraction(used: 50, included: 0), 0)
        XCTAssertEqual(BillingFormat.meterFraction(used: .nan, included: 100), 0)
        XCTAssertNil(BillingFormat.includedMinutes(nil))
    }

    func test_MAC_FORMAT_9_statusesAreComparedTrimmedAndLowercased() {
        XCTAssertEqual(BillingFormat.normalisedStatus(" Past_Due \n"), BillingFormat.subscriptionStatusPastDue)
        XCTAssertEqual(BillingFormat.normalisedStatus(nil), "")
    }

    /// ⛔ THE PLAN CARD NAMES THE PLAN, NOT ITS KEY. The four tiers read as the server's
    /// `PLAN_TIER_LABELS` (plan-urls.ts) spell them; build 20040 showed "VoicePro".
    func test_MAC_FORMAT_10_theFourTiersReadAsTheirPlanNames() {
        XCTAssertEqual(BillingCopy.planName("VoiceSolo"), "Voice Solo")
        XCTAssertEqual(BillingCopy.planName("VoiceStarter"), "Voice Starter")
        XCTAssertEqual(BillingCopy.planName("VoicePro"), "Voice Pro")
        XCTAssertEqual(BillingCopy.planName("VoiceStudio"), "Voice Studio")
        // Nothing normalises the column on write, so the lookup does.
        XCTAssertEqual(BillingCopy.planName(" voicepro\n"), "Voice Pro")
        XCTAssertEqual(BillingCopy.planTierLabels.count, 4)
    }

    /// ⚠️ AN UNKNOWN TIER IS SHOWN AS SENT, AND NO TIER IS NOT "Free".
    func test_MAC_FORMAT_11_anUnknownTierShowsAsSentAndNoneIsNoPlan() {
        XCTAssertEqual(BillingCopy.planName("Enterprise2027"), "Enterprise2027")
        XCTAssertEqual(BillingCopy.planName(nil), BillingCopy.planNone)
        XCTAssertEqual(BillingCopy.planName("  "), BillingCopy.planNone)
        XCTAssertEqual(BillingCopy.planNone, "No plan on this workspace")
    }

    /// ⛔ A NEW WORKSPACE'S WEEK IS SEVEN ZEROS, NOT AN EMPTY LIST, and it is the trend card's
    /// empty state (#180): the service's own answer for a new workspace is quiet, its
    /// ordinary answer is not, and one call anywhere in the window is enough to draw the chart.
    func test_MAC_FORMAT_12_aWeekOfZerosIsTheTrendCardsEmptyState() throws {
        let decoder = JSONDecoder()
        let new = try decoder.decode(
            AnalyticsResponse.self,
            from: Fixtures.data("mobile/district-analytics-new-workspace.json")
        )
        XCTAssertFalse(new.engagementTrends.isEmpty, "the fixture no longer records a series of zeros")
        XCTAssertTrue(AnalyticsTrendCard.isQuietWindow(new.engagementTrends))

        let busy = try decoder.decode(AnalyticsResponse.self, from: Fixtures.data("mobile/district-analytics.json"))
        XCTAssertFalse(AnalyticsTrendCard.isQuietWindow(busy.engagementTrends))

        var edited = try Fixtures.object("mobile/district-analytics-new-workspace.json")
        var days = try XCTUnwrap(edited["engagementTrends"] as? [[String: Any]])
        days[3]["calls"] = 1
        edited["engagementTrends"] = days
        let oneCall = try decoder.decode(AnalyticsResponse.self, from: JSONSerialization.data(withJSONObject: edited))
        XCTAssertFalse(AnalyticsTrendCard.isQuietWindow(oneCall.engagementTrends))
    }
}
