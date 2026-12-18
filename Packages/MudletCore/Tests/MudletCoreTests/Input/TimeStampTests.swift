import Foundation
import Testing

@testable import MudletCore

// Desktop's timestamps before each line and its latency box: Android's TimeStampFormatTest
@Suite struct TimeStampTests {
    private func date(_ ms: Int64) -> Date { Date(timeIntervalSince1970: Double(ms) / 1000) }

    @Test func aTimeStampIsDesktopsTwentyFourHourTimeToTheMillisecondAndASpace() throws {
        let utc = try #require(TimeZone(identifier: "UTC"))
        #expect(timeStamp(date(0), zone: utc) == "00:00:00.000 ")
        #expect(timeStamp(date(1_700_000_000_123), zone: utc) == "22:13:20.123 ")
        #expect(timeStamp(date(1_700_000_000_123), zone: try #require(TimeZone(identifier: "Europe/Berlin"))) == "23:13:20.123 ", "in the device's zone")
        #expect(timeStamp(date(1_700_000_000_999), zone: utc) == "22:13:20.999 ", "milliseconds are cut, not rounded up a second")
    }

    @Test func theLagIsTheNetworksAndTheProcessingsOrNoNetworksWithoutGa() {
        #expect(Lag(status: "0.250 0.004") == Lag(network: "0.250", processing: "0.004"))
        #expect(Lag(status: "- 0.004") == Lag(network: nil, processing: "0.004"))
        #expect(Lag(status: nil) == nil, "before the first")
        #expect(Lag(status: "") == nil, "once the profile closes")
    }
}
