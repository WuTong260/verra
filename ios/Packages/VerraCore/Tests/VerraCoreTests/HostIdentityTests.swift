import CryptoKit
import Foundation
import XCTest
@testable import VerraCore

final class HostIdentityTests: XCTestCase {
    func testHostIDAndAnswerVerificationMatchHostProtocol() throws {
        let hostPriv = P256.Signing.PrivateKey()
        let hostKey = Base64URL.encode(hostPriv.publicKey.x963Representation)
        let otherPriv = P256.Signing.PrivateKey()
        let otherKey = Base64URL.encode(otherPriv.publicKey.x963Representation)

        XCTAssertEqual(hostKey.count, HostIdentity.encodedPublicKeyLength)
        XCTAssertTrue(HostIdentity.isValidHostKey(hostKey))

        let hostID = try XCTUnwrap(HostIdentity.hostID(fromPublicKey: hostKey))
        XCTAssertEqual(hostID.count, HostIdentity.encodedHostIDLength)
        XCTAssertTrue(HostIdentity.isValidHostID(hostID))

        let offer = "offer-sdp"
        let answer = "answer-sdp"
        let payload = HostIdentity.signedAnswerPayload(offerSDP: offer, answerSDP: answer)
        let sig = Base64URL.encode(try hostPriv.signature(for: payload).rawRepresentation)

        XCTAssertTrue(HostIdentity.verifyAnswer(hostKey: hostKey, offerSDP: offer, answerSDP: answer, signature: sig))
        XCTAssertFalse(HostIdentity.verifyAnswer(hostKey: hostKey, offerSDP: offer, answerSDP: "answer-sdp-swapped", signature: sig))
        XCTAssertFalse(HostIdentity.verifyAnswer(hostKey: hostKey, offerSDP: "other-offer", answerSDP: answer, signature: sig))
        XCTAssertFalse(HostIdentity.verifyAnswer(hostKey: otherKey, offerSDP: offer, answerSDP: answer, signature: sig))
        XCTAssertFalse(HostIdentity.verifyAnswer(hostKey: hostKey, offerSDP: offer, answerSDP: answer, signature: "garbage"))
    }
}
