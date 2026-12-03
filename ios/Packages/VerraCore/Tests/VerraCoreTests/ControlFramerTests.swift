import Foundation
import XCTest
@testable import VerraCore

final class ControlFramerTests: XCTestCase {
    func testIncrementalFramingHandlesSplitAndCoalescedChunks() throws {
        let msg1 = try ControlFramer.encode(ClientControlMsg.fit(size: [2360, 1640]))
        let msg2 = try ControlFramer.encode(ClientControlMsg.fit(size: nil))
        let combined = msg1 + msg2

        var framer = ControlFramer()
        var decoded: [Data] = []
        for byte in combined {
            decoded.append(contentsOf: try framer.append(Data([byte])))
        }
        XCTAssertEqual(decoded.count, 2)

        let json1 = try XCTUnwrap(JSONSerialization.jsonObject(with: decoded[0]) as? [String: Any])
        XCTAssertEqual(json1["t"] as? String, "fit")
        XCTAssertEqual(json1["size"] as? [Int], [2360, 1640])

        let json2 = try XCTUnwrap(JSONSerialization.jsonObject(with: decoded[1]) as? [String: Any])
        XCTAssertEqual(json2["t"] as? String, "fit")
        XCTAssertTrue(json2["size"] is NSNull)
    }

    func testServerControlMsgDecodesKnownAndUnknownEvents() throws {
        let passJSON = Data(#"{"t":"pass","pass":"secret-pass","expires":1800000000}"#.utf8)
        let passMsg = try JSONDecoder().decode(ServerControlMsg.self, from: passJSON)
        XCTAssertEqual(passMsg, .pass(pass: "secret-pass", expires: 1_800_000_000, renewed: false))

        let deniedJSON = Data(#"{"t":"denied","msg":"no"}"#.utf8)
        XCTAssertEqual(
            try JSONDecoder().decode(ServerControlMsg.self, from: deniedJSON),
            .denied(msg: "no", ended: false)
        )

        let unknownJSON = Data(#"{"t":"futureFeature","foo":123}"#.utf8)
        XCTAssertEqual(
            try JSONDecoder().decode(ServerControlMsg.self, from: unknownJSON),
            .unknown(type: "futureFeature")
        )
    }
}
