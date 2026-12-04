import Foundation
import XCTest

final class ConnectionRequestWireTests: XCTestCase {
    private let id = "47fa7535-4d90-453d-8a63-2f8cb48650f4"

    func testWindowsRequestHasNoFramingOrNewlineAndPreservesTXTSpelling() {
        let data = ConnectionRequestWire.request(installID: id)
        XCTAssertEqual(data, Data(id.utf8))
        XCTAssertEqual(data?.count, 36)
        XCTAssertEqual(data.flatMap(ConnectionRequestWire.installID), id)
        XCTAssertEqual(ConnectionRequestWire.request(installID: id.uppercased()),
                       Data(id.uppercased().utf8))
    }

    func testRejectsMalformedTruncatedAndLineTerminatedRequests() {
        for value in [String(id.dropLast()), id + "\n", id + "x", String(repeating: "x", count: 36)] {
            XCTAssertNil(ConnectionRequestWire.installID(from: Data(value.utf8)))
            XCTAssertNil(ConnectionRequestWire.request(installID: value))
        }
        XCTAssertNil(ConnectionRequestWire.installID(from: Data(repeating: 255, count: 36)))
    }

    func testAcknowledgmentsAreExactlyTheTwoBytesExpectedByWindows() {
        XCTAssertEqual(ConnectionRequestWire.reply(accepted: true), Data([0x4f, 0x4b]))
        XCTAssertEqual(ConnectionRequestWire.reply(accepted: false), Data([0x4e, 0x4f]))
    }
}
