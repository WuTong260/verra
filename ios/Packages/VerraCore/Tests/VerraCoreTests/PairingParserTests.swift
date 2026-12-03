import Foundation
import XCTest
@testable import VerraCore

final class PairingParserTests: XCTestCase {
    private let code = "0123456789abcdef0123456789abcdef"

    func testParseSignInInputMirrorsAuthInputTests() {
        XCTAssertEqual(
            PairingParser.parseSignInInput("  https://example.workers.dev/app/#r=HostKey12345&l=\(code)  "),
            .link(code)
        )
        XCTAssertEqual(
            PairingParser.parseSignInInput("#r=HostKey12345&l=\(code.uppercased())"),
            .link(code)
        )
        XCTAssertEqual(PairingParser.parseSignInInput("l=\(code)"), .link(code))
        XCTAssertEqual(PairingParser.parseSignInInput("https://host.local/#t=abc123token"), .token("abc123token"))
        XCTAssertEqual(PairingParser.parseSignInInput("#t=abc123token"), .token("abc123token"))
        XCTAssertEqual(PairingParser.parseSignInInput("  \(code)  "), .token(code))
        XCTAssertEqual(PairingParser.parseSignInInput("my-host-token"), .token("my-host-token"))
        XCTAssertNil(PairingParser.parseSignInInput("   "))
        XCTAssertNil(PairingParser.parseSignInInput(""))
    }

    func testParseFullVerraQRCodeExtractsRelayHostKeyAndLink() {
        let fakeKey = String(repeating: "A", count: 87)
        let raw = "https://verra.example.workers.dev/app/?r=\(fakeKey)#l=\(code)"
        let parsed = PairingParser.parsePairing(raw)
        XCTAssertEqual(parsed?.relayURL?.absoluteString, "https://verra.example.workers.dev")
        XCTAssertEqual(parsed?.hostKey, fakeKey)
        XCTAssertEqual(parsed?.credential, .link(code))
    }
}
