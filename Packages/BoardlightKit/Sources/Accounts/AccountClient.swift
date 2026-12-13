import Foundation
import Library
import SystemConfiguration

/// The app's side of sign-in, plans and buying (SPEC 4.6). The server is the only source of
/// what somebody has paid for; the app keeps its last answer so that it works offline.
public struct AccountClient: Sendable {
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    /// How long the last answer is trusted without a connection.
    static let offlineDays = 14.0

    private let server: @Sendable () -> URL?
    private let secrets: any SecretStore
    private let deviceName: String
    private let send: Transport
    private let now: @Sendable () -> Date

    public init(server: @escaping @Sendable () -> URL?, secrets: any SecretStore, deviceName: String,
                send: @escaping Transport = { try await URLSession.shared.data(for: $0) },
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.server = server
        self.secrets = secrets
        self.deviceName = deviceName
        self.send = send
        self.now = now
    }

    /// The real one. A release build has the server's address in Info.plist; until there is
    /// one, `defaults write app.boardlight.mac serverURL …` sets it (server/README.md).
    public static func live() -> AccountClient {
        AccountClient(server: {
            let text = UserDefaults.standard.string(forKey: "serverURL")
                ?? Bundle.main.object(forInfoDictionaryKey: "BoardlightServerURL") as? String
            return text.flatMap { $0.isEmpty ? nil : URL(string: $0) }
        }, secrets: KeychainStore(), deviceName: (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? "Mac")
    }

    public var isConfigured: Bool { server() != nil }

    /// The server and session, when signed in.
    public var access: ServerAccess? {
        guard let url = server(), let session = secrets.read("session").flatMap({ String(data: $0, encoding: .utf8) })
        else { return nil }
        return ServerAccess(url: url, session: session)
    }

    /// Identifies this Mac to the server: a random number, nothing about the hardware.
    public var deviceID: UUID {
        if let data = secrets.read("device"), let id = UUID(uuidString: String(decoding: data, as: UTF8.self)) { return id }
        let id = UUID()
        secrets.write("device", Data(id.uuidString.utf8))
        return id
    }

    // MARK: Sign-in

    public func requestLink(email: String, name: String = "") async throws {
        _ = try await call("v1/auth/request", body: ["email": email, "name": name, "deviceId": deviceID.uuidString], signedIn: false)
    }

    /// Finishes signing in with the token of an emailed link.
    public func signIn(token: String, replacing mac: UUID? = nil) async throws -> Account {
        var body = ["token": token, "deviceId": deviceID.uuidString, "deviceName": String(deviceName.prefix(100))]
        body["replaceDeviceId"] = mac?.uuidString
        let data = try await call("v1/auth/exchange", body: body, signedIn: false)
        struct Answer: Decodable {
            var session: String
            var account: ServerAccount
        }
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        secrets.write("session", Data(answer.session.utf8))
        remember(answer.account)
        return answer.account.account
    }

    public func signOut() async {
        _ = try? await call("v1/auth/signout")
        forget()
    }

    private func forget() {
        secrets.write("session", nil)
        secrets.write("account", nil)
    }

    // MARK: The account

    public func account() async throws -> Account {
        try await account(from: call("v1/account", method: "GET"))
    }

    /// What this person is called on their classes and notes.
    public func setName(_ name: String) async throws -> Account {
        try await account(from: call("v1/profile", body: ["name": name]))
    }

    private struct Remembered: Codable {
        var at: Date
        var account: ServerAccount
    }

    private func remember(_ account: ServerAccount) {
        secrets.write("account", try? JSONEncoder().encode(Remembered(at: now(), account: account)))
    }

    /// The last answer, if someone is signed in and it isn't too old.
    public func rememberedAccount() -> Account? {
        guard access != nil, let data = secrets.read("account"),
              let remembered = try? JSONDecoder().decode(Remembered.self, from: data),
              now().timeIntervalSince(remembered.at) < Self.offlineDays * 86_400 else { return nil }
        return remembered.account.account
    }

    private func account(from data: Data) throws -> Account {
        let answer = try JSONDecoder().decode(ServerAccount.self, from: data)
        remember(answer)
        return answer.account
    }

    // MARK: Buying

    /// The payment page to open in the browser. `item` is "creator", "pack", "pro_monthly" and so on.
    public func checkout(_ item: String, currency: Currency) async throws -> URL {
        try url(from: await call("v1/billing/checkout", body: ["sku": item, "currency": currency.rawValue]))
    }

    public func billingPortal() async throws -> URL? {
        let data = try await call("v1/billing/portal")
        return (try? url(from: data))
    }

    public func cancelSubscription() async throws -> Account {
        try await account(from: call("v1/billing/cancel"))
    }

    public func setMember(_ email: String, remove: Bool) async throws -> Account {
        struct Member: Encodable {
            var email: String
            var remove: Bool
        }
        return try await account(from: call("v1/members", body: Member(email: email, remove: remove)))
    }

    public func prices() async throws -> PriceConfig {
        try JSONDecoder().decode(PriceConfig.self, from: await call("v1/prices", method: "GET", signedIn: false))
    }

    private func url(from data: Data) throws -> URL {
        struct Answer: Decodable { var url: String }
        // Only ever hand a web address to the browser.
        guard let url = URL(string: try JSONDecoder().decode(Answer.self, from: data).url),
              url.scheme == "https" else { throw ServerError(status: 200, message: "The server sent no payment page.") }
        return url
    }

    // MARK: Requests

    private func call(_ path: String, method: String = "POST", body: (some Encodable)? = Optional<String>.none,
                      signedIn: Bool = true) async throws -> Data {
        guard let base = server() else { throw ServerError(status: 0, code: "no_server", message: "There's no Boardlight server yet.") }
        var request: URLRequest
        if signedIn {
            guard let access else { throw ServerError(status: 401, code: "signed_out", message: "Sign in first.") }
            request = access.request(path, method: method)
        } else {
            request = URLRequest(url: base.appending(path: path))
            request.httpMethod = method
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        request.timeoutInterval = 30
        if let body { request.httpBody = try JSONEncoder().encode(body) }
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await send(request)
        } catch let error as URLError {
            throw ServerError(status: 0, code: "offline",
                              message: error.code == .notConnectedToInternet ? "You're offline." : "The Boardlight server can't be reached.")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            let failure = ServerError(status: status, body: data)
            // The session ended elsewhere: this Mac was signed out, or it sat unused too long.
            if failure.code == "signed_out" { forget() }
            throw failure
        }
        return data
    }
}

/// The account as the server describes it.
struct ServerAccount: Codable, Equatable {
    var email: String
    var name: String?
    var plan: PlanID
    var status: AccountStatus
    var creditsLeft: Int
    var creditsTotal: Int
    var packCredits: Int
    var renewsAt: String?
    var endsAt: String?
    var period: BillingPeriod?
    var members: [String]
    var seatsUsed: Int
    var billing: String?

    var account: Account {
        var account = Account(email: email, plan: plan, status: status, creditsLeft: creditsLeft, creditsTotal: creditsTotal,
                              renewalDate: Self.date(renewsAt), period: period, seatsUsed: seatsUsed, packCredits: packCredits)
        account.name = name.flatMap { $0.isEmpty ? nil : $0 }
        account.endsAt = Self.date(endsAt)
        account.members = members
        account.billing = billing
        return account
    }

    /// "2027-01-13T10:00:00.123456+00:00"; the fraction of a second doesn't matter here.
    static func date(_ text: String?) -> Date? {
        guard let text else { return nil }
        return ISO8601DateFormatter().date(from: text.replacing(#/\.\d+/#, with: ""))
    }
}
