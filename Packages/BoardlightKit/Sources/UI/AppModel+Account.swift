import Accounts
import Foundation
import Library

/// Where signing in has got to.
public enum SignInState: Equatable, Sendable {
    case idle
    case working
    /// A link was emailed to this address.
    case sent(String)
    /// Already signed in on two other Macs: pick one to sign out.
    case chooseMac(token: String, macs: [SignedInMac])
    case failed(String)
}

/// Sign-in, plans and buying (SPEC 4.6). The server decides what has been paid for; with
/// sample data everything stays a mock.
extension AppModel {
    public var usesRealAccount: Bool { isLive && !showsSampleData }

    /// There is a server to buy from and sign in to.
    public var hasServer: Bool { usesRealAccount && accounts?.isConfigured == true }

    /// Signed in, though the server may not be answering just now.
    public var hasSession: Bool { hasServer && accounts?.access != nil }

    /// The app is used signed in (the server can't be reached is not the same as signed out).
    /// A build with no server address, and the sample data, have nothing to sign in to.
    public var requiresSignIn: Bool { hasServer && !hasSession }

    /// Shows the last answer at once, then asks the server again.
    public func refreshAccount() async {
        guard usesRealAccount, let accounts else { return }
        store.account = accounts.rememberedAccount() ?? .signedOut
        guard accounts.access != nil else { return }
        do {
            let account = try await accounts.account()
            if usesRealAccount {
                store.account = account
                carryName()
            }
        } catch {
            if accounts.access == nil {
                store.account = .signedOut
                show("You were signed out on this Mac. Sign in again to continue.", kind: .info)
            }
        }
    }

    public func loadPrices() async {
        guard hasServer, let prices = try? await accounts?.prices() else { return }
        store.prices = prices
    }

    // MARK: Signing in

    public func sendSignInLink(to email: String, name: String = "") async {
        let email = email.trimmingCharacters(in: .whitespaces)
        guard hasServer, let accounts, !email.isEmpty else { return }
        signIn = .working
        do {
            try await accounts.requestLink(email: email, name: name.trimmingCharacters(in: .whitespaces))
            signIn = .sent(email)
        } catch let error as ServerError {
            signIn = .failed(error.status == 422 ? "That doesn't look like an email address." : error.message)
        } catch {
            signIn = .failed(error.localizedDescription)
        }
    }

    /// The link in the sign-in email: boardlight://signin?token=…
    public func open(_ url: URL) async {
        guard url.scheme == "boardlight", url.host() == "signin",
              let token = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "token" })?.value
        else { return }
        showAccount()
        await finishSignIn(token: token)
    }

    public func finishSignIn(token: String, replacing mac: UUID? = nil) async {
        guard hasServer, let accounts else { return }
        signIn = .working
        let wasSignedOut = requiresSignIn
        do {
            store.account = try await accounts.signIn(token: token, replacing: mac)
            signIn = .idle
            if wasSignedOut { sidebar = .library }
            carryName()
            show("Signed in as \(store.account.creator?.displayName ?? "you").")
        } catch let error as ServerError where error.code == "device_limit" {
            signIn = .chooseMac(token: token, macs: error.devices)
        } catch {
            signIn = .failed(error.localizedDescription)
        }
    }

    public func signOut() async {
        await accounts?.signOut()
        store.account = .signedOut
        signIn = .idle
    }

    /// Returns false if the name couldn't be saved.
    @discardableResult
    public func setName(_ name: String) async -> Bool {
        guard hasSession, let accounts else { return false }
        do {
            store.account = try await accounts.setName(name.trimmingCharacters(in: .whitespacesAndNewlines))
            carryName()
            show("Name saved.")
            return true
        } catch let error as ServerError {
            show(error.status == 422 ? "Use up to 60 letters for your name." : error.message, kind: .error)
        } catch {
            show(error.localizedDescription, kind: .error)
        }
        return false
    }

    /// Keeps the name on this person's own classes up to date.
    private func carryName() {
        guard let me = store.account.creator, me.name != nil else { return }
        for lecture in store.lectures where lecture.creator?.email == me.email && lecture.creator != me {
            store.update(lecture.id) { $0.creator = me }
            redrawNotesPDF(lecture.id)
        }
    }

    /// Puts the signed-in person on a class recorded while nobody was signed in.
    public func claim(_ id: UUID) {
        guard usesRealAccount, let me = store.account.creator, store.lecture(id)?.creator == nil else { return }
        store.update(id) { $0.creator = me }
        redrawNotesPDF(id)
    }

    public func showAccount() {
        openLectureID = nil
        settingsTab = .account
        sidebar = .settings
        attention += 1
    }

    // MARK: Buying

    /// A plan card was chosen. Cancelling is confirmed by the view first.
    public func choose(_ plan: PlanID, period: BillingPeriod) async {
        guard usesRealAccount else {
            store.switchPlan(plan)
            show("Mock checkout: you're on \(store.prices.plan(plan).name) now")
            return
        }
        switch plan {
        case .free: await cancelSubscription()
        case .creator: await buy("creator")
        case .pro, .institute: await buy("\(plan.rawValue)_\(period.rawValue)")
        }
    }

    public func buyCreditPack() async {
        guard usesRealAccount else {
            let credits = store.prices.creditPack.credits
            store.account.creditsLeft += credits
            store.account.creditsTotal += credits
            show("Mock checkout: \(credits) credits added")
            return
        }
        await buy("pack")
    }

    /// Opens the provider's payment page. `item` is "creator", "pack", "pro_monthly" and so on.
    public func buy(_ item: String) async {
        guard hasServer, let accounts else {
            show("Buying isn't available yet: there is no Boardlight server.", kind: .info)
            return
        }
        guard accounts.access != nil else {
            showAccount()
            show("Sign in first, so your purchase is yours on any Mac.", kind: .info)
            return
        }
        do {
            openPage(try await accounts.checkout(item, currency: store.currency))
            show("Finish paying in your browser. Your plan updates here.", kind: .info)
        } catch {
            show(error.localizedDescription, kind: .error)
        }
    }

    public func openBillingPortal() async {
        guard hasSession, let accounts else { return }
        do {
            if let url = try await accounts.billingPortal() {
                openPage(url)
            } else {
                show("Update your payment method from the email Razorpay sent you.", kind: .info)
            }
        } catch {
            show(error.localizedDescription, kind: .error)
        }
    }

    public func cancelSubscription() async {
        guard hasSession, let accounts else { return }
        do {
            store.account = try await accounts.cancelSubscription()
            let until = store.account.endsAt.map { " until \($0.formatted(date: .long, time: .omitted))" } ?? ""
            show("Cancelled. You keep your plan\(until).")
        } catch {
            show(error.localizedDescription, kind: .error)
        }
    }

    /// Adds or removes a teacher on an Institute plan. Returns false if the server refused.
    @discardableResult
    public func setMember(_ email: String, remove: Bool) async -> Bool {
        guard hasSession, let accounts else { return false }
        do {
            store.account = try await accounts.setMember(email.trimmingCharacters(in: .whitespaces), remove: remove)
            return true
        } catch let error as ServerError {
            show(error.status == 422 ? "That doesn't look like an email address." : error.message, kind: .error)
        } catch {
            show(error.localizedDescription, kind: .error)
        }
        return false
    }
}
