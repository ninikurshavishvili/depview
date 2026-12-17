import Testing
@testable import DepViewCore

struct PodVersionTests {
    @Test(arguments: [
        ("4.8.0", "5.8.1"), ("5.8.1", "5.12.2"), ("7.6", "7.6.1"), ("2.30909.1", "2.30910.0"),
        ("1.0.0-beta.1", "1.0.0"), ("1.0.0-beta.1", "1.0.0-beta.2"), ("9.9.9", "10.0.0"),
    ])
    func ordersNumberByNumber(lower: String, higher: String) throws {
        let low = try #require(PodVersion(lower))
        let high = try #require(PodVersion(higher))
        #expect(low < high)
        #expect(!(high < low))
    }

    @Test func missingNumbersCountAsZero() throws {
        #expect(try #require(PodVersion("7.6")) == #require(PodVersion("7.6.0")))
    }

    @Test(arguments: ["main", "", "v1.2.0", "1..2", "commit 0687f71"])
    func textThatIsntAVersionIsNil(_ text: String) {
        #expect(PodVersion(text) == nil)
    }

    @Test func majorIsTheFirstNumber() throws {
        #expect(try #require(PodVersion("10.18.0")).major == 10)
    }
}
