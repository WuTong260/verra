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

    func testSelectDisplayEncodesExactHostContractAndLayoutDecodesDisplays() throws {
        // Matches verra-host/src/control.rs: ClientMsg::SelectDisplay { id: u32 }
        // with #[serde(tag = "t", rename_all = "camelCase")]
        let framed = try ControlFramer.encode(ClientControlMsg.selectDisplay(id: 69733382))
        var framer = ControlFramer()
        let payloads = try framer.append(framed)
        XCTAssertEqual(payloads.count, 1)

        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: payloads[0]) as? [String: Any])
        XCTAssertEqual(Set(json.keys), Set(["t", "id"]))
        XCTAssertEqual(json["t"] as? String, "selectDisplay")
        XCTAssertEqual((json["id"] as? NSNumber)?.uint32Value, 69733382)

        let layoutJSON = Data(
            #"{"t":"layout","streams":[{"id":2,"width":2560,"height":1440,"x":1920,"y":0,"points_width":2560,"points_height":1440,"main":false,"builtin":false}],"displays":[{"id":1,"width":3024,"height":1964,"x":0,"y":0,"points_width":1512,"points_height":982,"main":true,"builtin":true},{"id":2,"width":2560,"height":1440,"x":1920,"y":0,"points_width":2560,"points_height":1440,"main":false,"builtin":false}]}"#.utf8
        )
        let decoded = try JSONDecoder().decode(ServerControlMsg.self, from: layoutJSON)
        guard case let .layout(streams, displays) = decoded else {
            return XCTFail("Expected .layout control message")
        }
        XCTAssertEqual(streams.map(\.id), [2])
        XCTAssertEqual(displays?.map(\.id), [1, 2])
    }
}
