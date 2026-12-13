import Accounts
import Capture
import Library
import XCTest
@testable import UI

/// Just enough of the Boardlight server for the app's side of it.
private final class StubServer: @unchecked Sendable {
    var plan = "free"
    var credits = 3
    var billing: String?
    var macsInTheWay = false
    private(set) var paths: [String] = []

    private var account: String {
        """
        {"email":"t@school.in","plan":"\(plan)","status":"active","creditsLeft":\(credits),"creditsTotal":60,"packCredits":0,
         "renewsAt":null,"endsAt":null,"period":null,"members":[],"seatsUsed":1,"billing":\(billing.map { "\"\($0)\"" } ?? "null")}
        """
    }

    var transport: AccountClient.Transport {
        { request in
            let path = request.url!.path()
            self.paths.append(path)
            var status = 200
            let body: String
            switch path {
            case "/v1/auth/exchange" where self.macsInTheWay && !String(decoding: request.httpBody ?? Data(), as: UTF8.self).contains("replaceDeviceId"):
                status = 409
                body = #"{"detail":{"code":"device_limit","message":"2 Macs","devices":[{"id":"6F1D2C3B-0000-4000-8000-000000000001","name":"Laptop"}]}}"#
            case "/v1/auth/exchange": body = "{\"session\":\"s\",\"account\":\(self.account)}"
            case "/v1/billing/checkout": body = #"{"url":"https://rzp.io/i/test"}"#
            case "/v1/auth/request", "/v1/auth/signout": body = "{}"
            default: body = self.account
            }
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            return (Data(body.utf8), response)
        }
    }
}

@MainActor
final class AccountFlowTests: XCTestCase {
    private let server = StubServer()
    private var defaults: UserDefaults!
    private var root: URL!
    private let suite = "boardlight.account.tests"
    private var opened: [URL] = []

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appending(path: "bl-acc-\(UUID())", directoryHint: .isDirectory)
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
        defaults.set(root.path, forKey: "outputFolder")
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: root)
    }

    private func makeModel(hasServer: Bool = true) -> AppModel {
        let client = AccountClient(server: { hasServer ? URL(string: "http://127.0.0.1:8787") : nil },
                                   secrets: MemoryStore(), deviceName: "Test Mac", send: server.transport)
        let environment = CaptureEnvironment(
            permission: { _ in .granted }, request: { _ in true }, sources: { [] }, microphones: { [] },
            defaultMicrophoneID: { nil })
        let model = AppModel(onboardingComplete: true, engine: IdleEngine(), accounts: client, environment: environment,
                             defaults: defaults)
        model.openPage = { [unowned self] in opened.append($0) }
        return model
    }

    func testARealLibraryStartsSignedOutNotWithAMockAccount() async throws {
        let model = makeModel()
        await model.refreshAccount()
        XCTAssertEqual(model.store.account, .signedOut)
        XCTAssertFalse(model.store.account.isOut, "nobody to be out of credits")
        XCTAssertTrue(model.store.account.hasWatermark)
        XCTAssertTrue(server.paths.isEmpty)
    }

    func testTheEmailedLinkSignsIn() async throws {
        let model = makeModel()
        await model.sendSignInLink(to: " t@school.in ")
        XCTAssertEqual(model.signIn, .sent("t@school.in"))
        server.plan = "pro"
        server.credits = 60
        await model.open(try XCTUnwrap(URL(string: "boardlight://signin?token=abc")))
        XCTAssertEqual(model.store.account.plan, .pro)
        XCTAssertEqual(model.signIn, .idle)
        XCTAssertEqual(model.settingsTab, .account)
        await model.signOut()
        XCTAssertEqual(model.store.account, .signedOut)
    }

    func testOtherLinksAreIgnored() async throws {
        let model = makeModel()
        for text in ["boardlight://delete?token=abc", "boardlight://signin", "https://signin?token=abc"] {
            await model.open(try XCTUnwrap(URL(string: text)))
        }
        XCTAssertTrue(server.paths.isEmpty)
    }

    func testAThirdMacChoosesOneToSignOut() async throws {
        let model = makeModel()
        server.macsInTheWay = true
        await model.finishSignIn(token: "abc")
        guard case .chooseMac(let token, let macs) = model.signIn else { return XCTFail("\(model.signIn)") }
        XCTAssertEqual(macs.map(\.name), ["Laptop"])
        await model.finishSignIn(token: token, replacing: macs[0].id)
        XCTAssertEqual(model.store.account.email, "t@school.in")
    }

    func testBuyingNeedsASignInAndThenOpensThePaymentPage() async throws {
        let model = makeModel()
        await model.choose(.pro, period: .yearly)
        XCTAssertTrue(opened.isEmpty)
        XCTAssertEqual(model.settingsTab, .account)

        await model.finishSignIn(token: "abc")
        await model.choose(.pro, period: .yearly)
        XCTAssertEqual(opened.map(\.host), ["rzp.io"])
        XCTAssertEqual(model.store.account.plan, .free, "paying is what changes the plan, not clicking")
        await model.buyCreditPack()
        XCTAssertEqual(opened.count, 2)
        XCTAssertEqual(model.store.account.creditsLeft, 3)
    }

    func testWithoutAServerNothingPretendsToBeBought() async throws {
        let model = makeModel(hasServer: false)
        await model.choose(.pro, period: .monthly)
        await model.buyCreditPack()
        XCTAssertEqual(model.store.account, .signedOut)
        XCTAssertTrue(opened.isEmpty)
    }

    func testWithSampleDataPlansStayAMock() async throws {
        let model = AppModel(onboardingComplete: true, defaults: defaults)
        await model.choose(.institute, period: .monthly)
        XCTAssertEqual(model.store.account.plan, .institute)
    }
}

/// A recorder that is never asked to record.
@MainActor
private final class IdleEngine: RecordingEngine {
    var onUnexpectedStop: ((String) -> Void)?
    var elapsed: TimeInterval = 0
    var level = 0.0
    var isPenActive = false
    func start(_ request: RecordingRequest) async throws {}
    func pause() {}
    func resume() {}
    func stop() async throws -> RecordingResult { RecordingResult(duration: 0, loggedInput: false, pointerHidden: false) }
}
