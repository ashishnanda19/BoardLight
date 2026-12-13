import Foundation

public enum PlanID: String, Codable, CaseIterable, Sendable, Identifiable {
    case free, creator, pro, institute
    public var id: String { rawValue }
}

public enum Currency: String, Codable, CaseIterable, Sendable {
    case inr, usd

    /// INR for Indian users, USD for everyone else.
    public static func detect(locale: Locale = .current) -> Currency {
        locale.region?.identifier == "IN" ? .inr : .usd
    }

    public var symbol: String { self == .inr ? "₹" : "$" }

    public func format(_ amount: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        if self == .inr { formatter.locale = Locale(identifier: "en_IN") } else { formatter.locale = Locale(identifier: "en_US") }
        return symbol + (formatter.string(from: amount as NSDecimalNumber) ?? "\(amount)")
    }
}

public enum BillingPeriod: String, Codable, CaseIterable, Sendable {
    case monthly, yearly
}

public struct PlanPrice: Codable, Hashable, Sendable {
    public var once: Decimal?
    public var monthly: Decimal?
    public var yearly: Decimal?

    /// Yearly saving compared with paying monthly for 12 months, as a whole percentage.
    public var yearlySavingPercent: Int? {
        guard let monthly, let yearly, monthly > 0 else { return nil }
        let full = monthly * 12
        let saving = (full - yearly) / full * 100
        return Int(truncating: NSDecimalNumber(decimal: saving).rounding(accordingToBehavior: nil))
    }
}

public struct PlanConfig: Codable, Hashable, Sendable, Identifiable {
    public enum Billing: String, Codable, Sendable { case free, once, subscription }
    public enum CreditsPeriod: String, Codable, Sendable { case month, once }
    public struct ExtraSeat: Codable, Hashable, Sendable { public var inr: Decimal; public var usd: Decimal }

    public var id: PlanID
    public var name: String
    public var tagline: String
    public var billing: Billing
    public var inr: PlanPrice
    public var usd: PlanPrice
    public var credits: Int
    public var creditsPeriod: CreditsPeriod
    public var seats: Int
    public var recommended: Bool
    public var extraSeat: ExtraSeat?
    public var features: [String]

    public func price(_ currency: Currency) -> PlanPrice { currency == .inr ? inr : usd }
}

public struct CreditPack: Codable, Hashable, Sendable {
    public var credits: Int
    public var inr: Decimal
    public var usd: Decimal
    public var validityMonths: Int
    public func price(_ currency: Currency) -> Decimal { currency == .inr ? inr : usd }
}

/// Prices and plan contents. Bundled as a default; Milestone 7 fetches the live copy from the backend.
public struct PriceConfig: Codable, Hashable, Sendable {
    public var version: Int
    public var creditDefinition: String
    public var plans: [PlanConfig]
    public var creditPack: CreditPack
    public var regenerationsFreePerLecture: Int
    public var longLectureMinutes: Int

    public func plan(_ id: PlanID) -> PlanConfig {
        plans.first { $0.id == id }!
    }

    public static func loadBundled() throws -> PriceConfig {
        guard let url = Bundle.module.url(forResource: "price_config", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try JSONDecoder().decode(PriceConfig.self, from: Data(contentsOf: url))
    }

    // Force-try is fine here: a malformed bundled config is a build error caught by LibraryTests.
    public static let bundled: PriceConfig = try! loadBundled()
}

// MARK: - Account

public enum AccountStatus: String, Codable, Sendable {
    case active
    /// A renewal payment failed; the plan stays active for a grace period.
    case paymentFailed
    /// The subscription ended; the account dropped to Free. Nothing made is lost.
    case expired
}

public struct Account: Hashable, Sendable {
    public var email: String?
    /// What the signed-in person calls themselves, shown on their classes and notes.
    public var name: String?
    public var plan: PlanID
    public var status: AccountStatus
    public var creditsLeft: Int
    public var creditsTotal: Int
    public var renewalDate: Date?
    public var period: BillingPeriod?
    public var seatsUsed: Int
    public var packCredits: Int
    /// When a cancelled subscription stops.
    public var endsAt: Date?
    /// The teachers added to an Institute plan, as seen by its owner.
    public var members: [String] = []
    /// Who takes the payments of a subscription this person can cancel: "razorpay" or "paddle".
    public var billing: String?

    /// Nobody is signed in: the Free plan, with no AI credits until they are.
    public static let signedOut = Account(email: nil, plan: .free, creditsLeft: 0, creditsTotal: 0, renewalDate: nil)

    public init(email: String?, plan: PlanID, status: AccountStatus = .active, creditsLeft: Int, creditsTotal: Int, renewalDate: Date?, period: BillingPeriod? = nil, seatsUsed: Int = 1, packCredits: Int = 0) {
        self.email = email
        self.plan = plan
        self.status = status
        self.creditsLeft = creditsLeft
        self.creditsTotal = creditsTotal
        self.renewalDate = renewalDate
        self.period = period
        self.seatsUsed = seatsUsed
        self.packCredits = packCredits
    }

    /// Two or fewer credits left: the meter turns red.
    public var isLow: Bool { isSignedIn && creditsLeft <= 2 }
    public var isOut: Bool { isSignedIn && creditsLeft <= 0 }
    public var hasWatermark: Bool { plan == .free }
    public var isSignedIn: Bool { email != nil }
    public var creator: Creator? { email.map { Creator(name: name, email: $0) } }
}
