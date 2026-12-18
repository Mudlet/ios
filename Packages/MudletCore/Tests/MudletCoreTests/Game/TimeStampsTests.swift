import Foundation
import Testing
@testable import MudletCore

struct TimeStampsTests {
    @Test func aTimeStampIsDesktopsTwentyFourHourTimeToTheMillisecondAndASpace() throws {
        let utc = try #require(TimeZone(identifier: "UTC"))
        #expect(timeStamp(0, zone: utc) == "00:00:00.000 ")
        #expect(timeStamp(1_700_000_000_123, zone: utc) == "22:13:20.123 ")
        #expect(timeStamp(1_700_000_000_123, zone: try #require(TimeZone(identifier: "Europe/Berlin"))) == "23:13:20.123 ", "in the device's zone")
    }

    @Test func theLagIsTheNetworksAndTheProcessingsOrNoNetworksWithoutGa() {
        #expect(Lag.of("0.250 0.004") == Lag(network: "0.250", processing: "0.004"))
        #expect(Lag.of("- 0.004") == Lag(network: nil, processing: "0.004"))
        #expect(Lag.of(nil) == nil, "before the first")
        #expect(Lag.of("") == nil, "once the profile closes")
    }
}
