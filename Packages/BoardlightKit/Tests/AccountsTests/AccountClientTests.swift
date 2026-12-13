import Foundation
import Library
import XCTest
@testable import Accounts

/// Answers requests from a list, and records them.
private final class FakeServer: @unchecked Sendable {
    var answers: [(status: Int, body: String)] = []
    private(set) var requests: [URLRequest] = []
    var offline = false

    var transport: AccountClient.Transport {
        { request in
            if self.offline { throw URLError(.notConnectedToInternet) }
            self.requests.append(request)
            let answer = self.answers.removeFirst()
            let response = HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: nil)!
            return (Data(answer.body.utf8), response)
        }
    }

    func body(_ index: Int) throws -> [String: String] {
        try JSONDecoder().decode([String: String].self, from: XCTUnwrap(requests[index].httpBody))
    }
}

private func account(plan: String = "pro", credits: Int = 59) -> String {
    """
    {"email":"t@school.in","plan":"\(plan)","status":"active","creditsLeft":\(credits),"creditsTotal":60,"packCredits":0,
     "renewsAt":"2027-01-13T10:00:00.123456+00:00","endsAt":null,"period":"monthly","owner":true,"members":[],
     "seatsUsed":1,"billing":"razorpay"}
    """
}

final class AccountClientTests: XCTestCase {
    private let server = FakeServer()
    private let secrets = MemoryStore()

    private func client(now: Date = Date()) -> AccountClient {
        AccountClient(server: { URL(string: "http://127.0.0.1:8787") }, secrets: secrets, deviceName: "Studio Mac",
                      send: server.transport, now: { now })
    }

    func testSigningInKeepsTheSessionAndSendsItAfterwards() async throws {
        server.answers = [(200, "{\"sent\":true}"), (200, "{\"session\":\"abc\",\"account\":\(account())}"), (200, account())]
        let client = client()
        XCTAssertNil(client.access)
        try await client.requestLink(email: "t@school.in")
        let signedIn = try await client.signIn(token: "link-token")
        XCTAssertEqual(signedIn.plan, .pro)
        XCTAssertEqual(signedIn.creditsLeft, 59)
        XCTAssertNotNil(signedIn.renewalDate)
        XCTAssertEqual(signedIn.billing, "razorpay")
        XCTAssertFalse(signedIn.hasWatermark)
        XCTAssertEqual(try server.body(0)["deviceId"], try server.body(1)["deviceId"])
        XCTAssertEqual(try server.body(1)["deviceName"], "Studio Mac")

        _ = try await client.account()
        XCTAssertEqual(server.requests[2].value(forHTTPHeaderField: "Authorization"), "Bearer abc")
    }

    func testTheLastAnswerIsTrustedOfflineForTwoWeeks() async throws {
        server.answers = [(200, "{\"session\":\"abc\",\"account\":\(account())}")]
        _ = try await client().signIn(token: "t")
        server.offline = true
        do {
            _ = try await client().account()
            XCTFail("offline")
        } catch let error as ServerError {
            XCTAssertEqual(error.code, "offline")
        }
        XCTAssertEqual(client(now: Date(timeIntervalSinceNow: 13 * 86_400)).rememberedAccount()?.plan, .pro)
        XCTAssertNil(client(now: Date(timeIntervalSinceNow: 15 * 86_400)).rememberedAccount())
    }

    func testAnEndedSessionIsForgotten() async throws {
        server.answers = [(200, "{\"session\":\"abc\",\"account\":\(account())}"),
                          (401, "{\"detail\":{\"code\":\"signed_out\",\"message\":\"Sign in.\"}}")]
        let client = client()
        _ = try await client.signIn(token: "t")
        _ = try? await client.account()
        XCTAssertNil(client.access)
        XCTAssertNil(client.rememberedAccount())
    }

    func testTooManyMacsAreListed() async throws {
        server.answers = [(409, """
        {"detail":{"code":"device_limit","message":"2 Macs","devices":[{"id":"6F1D2C3B-0000-4000-8000-000000000001","name":"Laptop"}]}}
        """)]
        do {
            _ = try await client().signIn(token: "t")
            XCTFail("expected a refusal")
        } catch let error as ServerError {
            XCTAssertEqual(error.devices.map(\.name), ["Laptop"])
        }
    }

    func testOnlyAWebAddressIsOpenedForPayment() async throws {
        server.answers = [(200, "{\"session\":\"abc\",\"account\":\(account())}"),
                          (200, "{\"url\":\"file:///etc/passwd\"}"), (200, "{\"url\":\"https://rzp.io/i/x\"}")]
        let client = client()
        _ = try await client.signIn(token: "t")
        do {
            _ = try await client.checkout("pack", currency: .inr)
            XCTFail("expected a refusal")
        } catch {}
        let url = try await client.checkout("pack", currency: .inr)
        XCTAssertEqual(url.host(), "rzp.io")
        XCTAssertEqual(try server.body(2), ["sku": "pack", "currency": "inr"])
    }
}

/// Against a running server and a signed-in session (see LiveServerNotesTests).
final class LiveServerAccountTests: XCTestCase {
    func testTheAppAndServerAgreeOnTheFormat() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let url = environment["BOARDLIGHT_NOTES_SERVER"].flatMap(URL.init(string:)),
              let session = environment["BOARDLIGHT_SESSION"] else {
            throw XCTSkip("set BOARDLIGHT_NOTES_SERVER and BOARDLIGHT_SESSION")
        }
        let secrets = MemoryStore()
        secrets.write("session", Data(session.utf8))
        let client = AccountClient(server: { url }, secrets: secrets, deviceName: "Test")
        let account = try await client.account()
        XCTAssertEqual(account.plan, .free)
        let prices = try await client.prices()
        XCTAssertEqual(prices, PriceConfig.bundled)
        do {
            _ = try await client.checkout("pack", currency: .inr)
            XCTFail("payments are not set up on this server")
        } catch let error as ServerError {
            XCTAssertEqual(error.code, "payments_off")
        }
        do {
            _ = try await client.setMember("x@example.com", remove: false)
            XCTFail("not an institute")
        } catch let error as ServerError {
            XCTAssertEqual(error.code, "not_allowed")
        }
        let named = try await client.setName("Live Creator")
        XCTAssertEqual(named.name, "Live Creator")
        print("LIVE account:", named)
    }
}
