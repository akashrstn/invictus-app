import XCTest
import SwiftData
@testable import Invictus

/// The pairing form (8 digits as two boxes of 4, tries left, when Pair is allowed), the address
/// typed by the user, the launch arguments, and pairing end to end against the fixture server.
final class PairingFormTests: XCTestCase {
    func testCodeKeepsOnlyDigitsAndAtMostEight() {
        var form = PairingForm()
        form.setCode("12a34 56-7890")
        XCTAssertEqual(form.code, "12345678")
    }

    func testBoxesSplitTheCodeIntoTwoGroupsOfFour() {
        var form = PairingForm()
        form.setCode("123456")
        XCTAssertEqual(form.boxes, ["1234", "56"])
        form.setCode("")
        XCTAssertEqual(form.boxes, ["", ""])
        form.setCode("12345678")
        XCTAssertEqual(form.boxes, ["1234", "5678"])
    }

    func testPairNeedsEightDigitsAndAnAddress() {
        var form = PairingForm()
        form.setCode("1234567")
        form.address = "example.invalid"
        XCTAssertFalse(form.canPair)
        form.setCode("12345678")
        XCTAssertTrue(form.canPair)
        form.address = "   "
        XCTAssertFalse(form.canPair)
    }

    func testHintCountsTriesDown() {
        var form = PairingForm()
        XCTAssertEqual(form.hint, "The code lasts 10 minutes. 5 tries left.")
        form.setCode("12345678")
        form.codeRefused()
        XCTAssertEqual(form.triesLeft, 4)
        XCTAssertEqual(form.code, "")
        XCTAssertEqual(form.hint, "The code lasts 10 minutes. 4 tries left.")
        form.codeRefused()
        form.codeRefused()
        form.codeRefused()
        XCTAssertEqual(form.hint, "The code lasts 10 minutes. 1 try left.")
        form.codeRefused()
        form.codeRefused()
        XCTAssertEqual(form.triesLeft, 0)
        form.address = "example.invalid"
        form.setCode("12345678")
        XCTAssertFalse(form.canPair, "no tries left: a new code is needed")
        form.newCodeSent()
        XCTAssertEqual(form.triesLeft, 5)
        XCTAssertEqual(form.code, "")
    }

    func testMessagesForErrors() {
        XCTAssertEqual(PairingForm.message(for: APIError.offline), "No connection to the server.")
        XCTAssertEqual(PairingForm.message(for: APIError.server(status: 429, message: nil)),
                       "Wait a minute before asking for another code.")
        XCTAssertEqual(PairingForm.message(for: APIError.server(status: 503, message: nil)),
                       "This server cannot send codes yet.")
        XCTAssertEqual(PairingForm.message(for: PairingFailure.badAddress),
                       "That server address does not look right.")
    }

    func testServerAddressAddsHttpsWhenMissing() {
        XCTAssertEqual(ServerAddress.url(from: "example.invalid")?.absoluteString, "https://example.invalid")
        XCTAssertEqual(ServerAddress.url(from: " https://example.invalid/ ")?.absoluteString, "https://example.invalid")
        XCTAssertEqual(ServerAddress.url(from: "http://example.invalid:8080")?.absoluteString,
                       "http://example.invalid:8080")
        XCTAssertNil(ServerAddress.url(from: ""))
        XCTAssertNil(ServerAddress.url(from: "   "))
        XCTAssertNil(ServerAddress.url(from: "not an address"))
    }

    func testLaunchArguments() {
        let plain = LaunchOptions(arguments: ["Invictus"], environment: [:])
        XCTAssertFalse(plain.fixtureServer)
        XCTAssertFalse(plain.resetState)
        XCTAssertFalse(plain.unpaired)
        XCTAssertFalse(plain.isUnitTestHost)

        let ui = LaunchOptions(arguments: ["Invictus", "-fixtureServer", "-resetState", "-unpaired"], environment: [:])
        XCTAssertTrue(ui.fixtureServer)
        XCTAssertTrue(ui.resetState)
        XCTAssertTrue(ui.unpaired)

        let hosted = LaunchOptions(arguments: [], environment: ["XCTestConfigurationFilePath": "/x"])
        XCTAssertTrue(hosted.isUnitTestHost)
    }

    func testMemoryTokenStore() {
        let store = TokenStore(useKeychain: false)
        XCTAssertNil(store.token)
        XCTAssertTrue(store.save("fixture-token-x"))
        XCTAssertEqual(store.token, "fixture-token-x")
        store.clear()
        XCTAssertNil(store.token)
    }

    func testAppVersionText() {
        XCTAssertEqual(AppInfo.versionText(info: ["CFBundleShortVersionString": "0.0.7", "CFBundleVersion": "7"]),
                       "0.0.7 (7)")
        XCTAssertEqual(AppInfo.versionText(info: nil), "? (?)")
    }
}

@MainActor
final class PairingFlowTests: XCTestCase {
    private func makeModel(_ arguments: [String]) throws -> AppModel {
        AppModel(container: try makeContainer(inMemory: true),
                 options: LaunchOptions(arguments: arguments, environment: [:]),
                 tokens: TokenStore(useKeychain: false))
    }

    func testFixtureModeIsPairedAtLaunch() throws {
        let model = try makeModel(["-fixtureServer"])
        XCTAssertTrue(model.isPaired)
        XCTAssertNotNil(model.tokens.token)
        XCTAssertEqual(model.serverAddress, FixtureServer.shared.baseURL.absoluteString)
    }

    func testUnpairedStartsOnPairing() throws {
        let model = try makeModel(["-fixtureServer", "-unpaired"])
        XCTAssertFalse(model.isPaired)
        XCTAssertNil(model.engine)
    }

    func testPairingAgainstTheFixtureServer() async throws {
        let model = try makeModel(["-fixtureServer", "-unpaired"])

        // A wrong code is refused with 403.
        do {
            try await model.pair(address: "example.invalid", code: "00000000")
            XCTFail("a wrong code should be refused")
        } catch {
            XCTAssertEqual(error as? APIError, .server(status: 403, message: "pairing refused"))
        }
        XCTAssertFalse(model.isPaired)

        // A new code resets the tries; the fixture code then pairs.
        try await model.requestCode(address: "example.invalid")
        try await model.pair(address: "example.invalid", code: FixtureServer.pairingCode)
        XCTAssertTrue(model.isPaired)
        XCTAssertNotNil(model.tokens.token)

        let state = try SyncState.current(in: model.container.mainContext)
        XCTAssertEqual(state.serverURL, FixtureServer.shared.baseURL.absoluteString)
        XCTAssertNotNil(state.deviceId)

        // The new engine syncs with the stored token.
        await model.engine?.syncNow()
        let blocks = try model.container.mainContext.fetch(FetchDescriptor<Block>())
        XCTAssertFalse(blocks.isEmpty)
        XCTAssertNotNil(model.engine?.lastSyncedAt)
    }

    func testUnpairForgetsTheToken() throws {
        let model = try makeModel(["-fixtureServer"])
        XCTAssertTrue(model.isPaired)
        model.unpair()
        XCTAssertFalse(model.isPaired)
        XCTAssertNil(model.tokens.token)
        XCTAssertNil(model.engine)
        // The address stays, so pairing again only needs a code.
        XCTAssertNotNil(model.serverAddress)
    }
}
