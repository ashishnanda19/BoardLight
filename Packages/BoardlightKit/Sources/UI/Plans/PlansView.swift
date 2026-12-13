import DesignSystem
import Library
import SwiftUI

struct PlansView: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: LectureStore
    @State private var period: BillingPeriod = .monthly
    @State private var confirmingCancel = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.lg) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        HeadlineWithMark("Pick a plan that fits your classes.", highlighted: "your classes.", style: .h1)
                        Text("Record a class. Get notes and reels automatically. Recording, captions and filler cuts are free forever.")
                            .textStyle(.body).foregroundStyle(Palette.muted)
                    }
                    Spacer(minLength: Space.lg)
                    VStack(alignment: .trailing, spacing: Space.xs) {
                        SegmentedPills(selection: $period, options: [
                            .init(.monthly, title: "Monthly"),
                            .init(.yearly, title: "Yearly · save \(store.prices.plan(.pro).price(store.currency).yearlySavingPercent ?? 30)%"),
                        ])
                        SegmentedPills(selection: $store.currency, options: [
                            .init(.inr, title: "₹ INR", accessibilityLabel: "Indian rupees"),
                            .init(.usd, title: "$ USD", accessibilityLabel: "US dollars"),
                        ], compact: true)
                    }
                }

                HStack(alignment: .top, spacing: Space.lg) {
                    ForEach(store.prices.plans) { plan in
                        PlanCard(plan: plan, currency: store.currency, period: period, isCurrent: store.account.plan == plan.id,
                                 note: note(for: plan)) {
                            if plan.id == .free, model.usesRealAccount {
                                confirmingCancel = true
                            } else {
                                Task { await model.choose(plan.id, period: period) }
                            }
                        }
                    }
                }
                .padding(.top, Space.md)

                creditPackRow
                footer
            }
            .padding(Space.xl)
            .padding(.bottom, Space.md)
        }
        .confirmationDialog("Cancel your subscription?", isPresented: $confirmingCancel) {
            Button("Cancel subscription", role: .destructive) { Task { await model.cancelSubscription() } }
            Button("Keep it", role: .cancel) {}
        } message: {
            Text("You keep your plan until the time you have paid for ends. Your classes, notes and reels stay.")
        }
    }

    /// With a real account, moving to Free means cancelling; there is nothing to "choose" otherwise.
    private func note(for plan: PlanConfig) -> String? {
        guard model.usesRealAccount, plan.id == .free, store.account.billing == nil || store.account.endsAt != nil else { return nil }
        return "Always included"
    }

    private var creditPackRow: some View {
        let pack = store.prices.creditPack
        return HStack(spacing: Space.md) {
            Image(systemName: "plus.circle")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Palette.ink)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Palette.highlight))
                .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Stroke.border))
            VStack(alignment: .leading, spacing: 2) {
                Text("Need more AI lectures? \(pack.credits) credits for \(store.currency.format(pack.price(store.currency))).")
                    .textStyle(.bodySemibold).foregroundStyle(Palette.ink)
                Text("Works on any plan, including Free. Credits last \(pack.validityMonths) months. 7-day refund.")
                    .textStyle(.small).foregroundStyle(Palette.muted)
            }
            Spacer()
            SecondaryButton("Buy credit pack", systemImage: "cart") {
                Task { await model.buyCreditPack() }
            }
        }
        .padding(Space.md)
        .inkBordered(fill: Palette.surface, cornerRadius: Radius.card)
    }

    private var footer: some View {
        HStack(alignment: .top, spacing: Space.xl) {
            FooterNote(systemImage: "lock.shield", title: "Private by design", text: "Recording, captions, reels and basic notes run on your Mac and work offline. For AI notes, only the transcript text is sent, never your video or audio.")
            FooterNote(systemImage: store.currency == .inr ? "indianrupeesign.circle" : "creditcard", title: store.currency == .inr ? "Pay with UPI, cards or net banking" : "Secure checkout", text: store.currency == .inr ? "Payments by Razorpay. Institute plans get one invoice with GST details." : "Our payment partner handles sales tax for your country.")
            FooterNote(systemImage: "arrow.uturn.backward.circle", title: "No surprises", text: "Hard monthly caps and no automatic overage charges. If a plan ends, you drop to Free and keep everything you made.")
        }
    }
}

private struct FooterNote: View {
    let systemImage: String
    let title: String
    let text: String
    var body: some View {
        HStack(alignment: .top, spacing: Space.sm) {
            Image(systemName: systemImage).font(.system(size: 16, weight: .medium)).foregroundStyle(Palette.ink)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).textStyle(.smallSemibold).foregroundStyle(Palette.ink)
                Text(text).textStyle(.caption).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PlanCard: View {
    let plan: PlanConfig
    let currency: Currency
    let period: BillingPeriod
    let isCurrent: Bool
    /// Shown instead of a button.
    var note: String? = nil
    let choose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(plan.name).textStyle(.h3).foregroundStyle(Palette.ink)
                Text(plan.tagline).textStyle(.small).foregroundStyle(Palette.muted).lineLimit(2, reservesSpace: true)
            }
            priceBlock
            Rectangle().fill(Palette.line).frame(height: 1)
            VStack(alignment: .leading, spacing: Space.xs) {
                ForEach(plan.features, id: \.self) { feature in
                    HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .heavy))
                            .foregroundStyle(plan.recommended ? Palette.accent : Palette.ink)
                        Text(feature)
                            .textStyle(.small)
                            .foregroundStyle(Palette.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Spacer(minLength: Space.xs)
            if isCurrent || note != nil {
                Text(isCurrent ? "Your current plan" : note ?? "")
                    .textStyle(.smallSemibold).foregroundStyle(Palette.muted)
                    .frame(maxWidth: .infinity).frame(height: 38)
                    .overlay(Capsule().strokeBorder(Palette.line, style: StrokeStyle(lineWidth: Stroke.border, dash: [5, 4])))
            } else if plan.recommended {
                Button(action: choose) { Text(cta).frame(maxWidth: .infinity) }.buttonStyle(.primary)
            } else {
                Button(action: choose) { Text(cta).frame(maxWidth: .infinity) }.buttonStyle(.secondary)
            }
        }
        .padding(Space.lg)
        .frame(maxWidth: .infinity, minHeight: 440, alignment: .topLeading)
        .inkBordered(fill: Palette.surface, cornerRadius: Radius.card, lineWidth: plan.recommended ? 3 : Stroke.border)
        .modifier(RecommendedShadow(active: plan.recommended))
        .overlay(alignment: .top) {
            if plan.recommended {
                Chip("Most popular", systemImage: "star.fill", tone: .highlight).offset(y: -12)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var priceBlock: some View {
        let price = plan.price(currency)
        let amount: Decimal
        let suffix: String
        var note: String?
        switch plan.billing {
        case .free:
            amount = 0; suffix = "forever"
        case .once:
            amount = price.once ?? 0; suffix = "once"; note = "One-time licence"
        case .subscription:
            if period == .yearly, let yearly = price.yearly {
                amount = yearly; suffix = "/year"
                if let saving = price.yearlySavingPercent { note = "Save \(saving)% vs monthly" }
            } else {
                amount = price.monthly ?? 0; suffix = "/month"
                if plan.seats > 1 { note = "For \(plan.seats) teachers" }
            }
        }
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(currency.format(amount))
                    .font(.bl(.bricolageExtraBold, size: 38))
                    .tracking(-1.1)
                    .foregroundStyle(Palette.ink)
                Text(suffix).textStyle(.smallMedium).foregroundStyle(Palette.muted)
            }
            Text(note ?? " ").textStyle(.caption).foregroundStyle(Palette.muted)
        }
        .accessibilityElement(children: .combine)
    }

    private var cta: String {
        switch plan.billing {
        case .free: "Switch to Free"
        case .once: "Buy \(plan.name)"
        case .subscription: "Choose \(plan.name)"
        }
    }
}

private struct RecommendedShadow: ViewModifier {
    let active: Bool
    func body(content: Content) -> some View {
        if active {
            content.hardShadow(cornerRadius: Radius.card, interactive: true)
        } else {
            content
        }
    }
}

// MARK: - Upgrade sheet

/// Shown when an AI job starts without credits. Never a dead end: basic notes are always offered.
struct UpgradeSheet: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var store: LectureStore
    @Environment(\.dismiss) private var dismiss
    @State private var choice: Choice = .pack

    enum Choice: Hashable { case pack, upgrade, basic }

    var body: some View {
        let pack = store.prices.creditPack
        let pro = store.prices.plan(.pro)
        VStack(alignment: .leading, spacing: Space.lg) {
            HStack(alignment: .top) {
                Image(systemName: "sparkles")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(Palette.onHighlight)
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(Palette.highlight))
                    .overlay(Circle().strokeBorder(Palette.ink, lineWidth: Stroke.border))
                Spacer()
                IconButton("xmark", label: "Close", bordered: false) { dismiss() }
            }
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("You're out of AI credits").textStyle(.h2).foregroundStyle(Palette.ink)
                Text("This class can still get notes. Pick what works for you:")
                    .textStyle(.body).foregroundStyle(Palette.muted)
            }
            VStack(spacing: Space.sm) {
                ChoiceRow(selected: choice == .pack, systemImage: "plus.circle", title: "Buy \(pack.credits) credits", price: store.currency.format(pack.price(store.currency)), detail: "Works on any plan. Credits last \(pack.validityMonths) months.") { choice = .pack }
                if store.account.plan != .pro && store.account.plan != .institute {
                    ChoiceRow(selected: choice == .upgrade, systemImage: "arrow.up.circle", title: "Upgrade to Pro", price: store.currency.format(pro.price(store.currency).monthly ?? 0) + "/month", detail: "\(pro.credits) AI lectures every month, priority processing.") { choice = .upgrade }
                }
                ChoiceRow(selected: choice == .basic, systemImage: "laptopcomputer", title: "Make basic notes for free", price: "Free", detail: "Made on your Mac, no AI and no credit. You can upgrade them later.") { choice = .basic }
            }
            HStack {
                Text("Only the transcript text is sent for AI notes.").textStyle(.caption).foregroundStyle(Palette.muted)
                Spacer()
                SecondaryButton("Not now") { dismiss() }
                PrimaryButton(primaryTitle) { act() }
            }
        }
        .padding(Space.xl)
        .frame(width: 540)
        .windowBackground()
    }

    private var primaryTitle: String {
        switch choice {
        case .pack: "Buy credits"
        case .upgrade: "See Pro"
        case .basic: "Make basic notes"
        }
    }

    private func act() {
        dismiss()
        switch choice {
        case .pack:
            Task { await model.buyCreditPack() }
        case .upgrade:
            model.showPlans()
        case .basic:
            if model.usesRealAccount, let id = model.upgradeLecture {
                model.requestNotes(id, basicOnly: true)
            }
            model.show("Making basic notes on your Mac…", kind: .info)
        }
    }
}

private struct ChoiceRow: View {
    let selected: Bool
    let systemImage: String
    let title: String
    let price: String
    let detail: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.md) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(selected ? Palette.accent : Palette.ink)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).textStyle(.bodySemibold).foregroundStyle(Palette.ink)
                    Text(detail).textStyle(.small).foregroundStyle(Palette.muted)
                }
                Spacer()
                Text(price).textStyle(.bodySemibold).foregroundStyle(Palette.ink)
            }
            .padding(Space.md)
            .inkBordered(fill: Palette.surface, cornerRadius: Radius.card, lineWidth: selected ? 3 : Stroke.border, stroke: selected ? Palette.accent : Palette.ink)
            .contentShape(RoundedRectangle(cornerRadius: Radius.card))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }
}
