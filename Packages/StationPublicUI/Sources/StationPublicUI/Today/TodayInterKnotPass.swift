import StationCore
import StationDesignKit
import SwiftUI

struct TodayPassTicket {
    static let rates = PatchIncomeCalculator.Rates()

    enum Presentation {
        case peek
        case expanded

        var toggled: Self { self == .peek ? .expanded : .peek }
        var sealSize: OLEDChromaSeal.PassSize { self == .peek ? .peek : .ticket }
    }

    let daysLeft: Int
    let expiresAt: Date
    let claimedToday: Bool?
    let polychromesRemaining: Int

    init(snapshot: TodaySnapshot, expiresAt: Date, daysLeft: Int, in inputs: PublicInputs) {
        let card = snapshot.memberCard
        self.daysLeft = daysLeft
        self.expiresAt = expiresAt
        claimedToday = TodayFormat.memberCardClaim(snapshot, in: inputs)
        polychromesRemaining = daysLeft == card.daysRemaining
            ? card.polychromesRemaining : daysLeft * Self.rates.membershipPolychromesPerDay
    }

    var remainingInBlock: Int { (daysLeft - 1) % Self.rates.membershipDays + 1 }

    func seal(for presentation: Presentation) -> OLEDChromaSeal.Variant {
        .dailyPass(presentation.sealSize, claimed: claimedToday == true)
    }
}

struct TodayInterKnotPass: View {
    let ticket: TodayPassTicket
    let tucked: Bool
    @State private var presentation = TodayPassTicket.Presentation.peek
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            withAnimation(PublicMotion.unlessReduced(PublicMotion.chamberFill, reduceMotion)) {
                presentation = presentation.toggled
            }
        } label: {
            switch presentation {
            case .peek: peek.transition(.opacity)
            case .expanded: expanded.transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Inter-Knot Pass")
        .accessibilityValue(accessibilityValue)
        .accessibilityHint(presentation == .peek ? "Expands the pass" : "Collapses the pass")
    }

    private var accessibilityValue: String {
        let days = "\(ticket.daysLeft) \(ticket.daysLeft == 1 ? "day" : "days") left"
        let claim = switch ticket.claimedToday {
        case true?: "Claimed today"
        case false?: "Unclaimed today"
        case nil: "Today's claim status unavailable"
        }
        let detail = presentation == .expanded
            ? ", expanded, ends \(TodayFormat().weekdayMonthDay(ticket.expiresAt)), \(ticket.polychromesRemaining) Polychromes to come"
            : ", collapsed"
        return "\(days), \(claim)\(detail)"
    }

    private var peek: some View {
        let overlap: CGFloat = tucked ? 20 : 0
        let shape = UnevenRoundedRectangle(topLeadingRadius: tucked ? 0 : 16, bottomLeadingRadius: 16,
                                           bottomTrailingRadius: 16, topTrailingRadius: tucked ? 0 : 16)
        return HStack(spacing: 8) {
            Image(systemName: "sparkle")
                .fixedPublicFont(.symbol(17, .semibold))
                .foregroundStyle(Self.yellow)
            daysLeft
            Spacer(minLength: 4)
            seal
        }
        .padding(.horizontal, 12)
        .frame(height: 56)
        .overlay(alignment: .bottom) { pullPill.padding(.bottom, 5) }
        .overlay(alignment: .top) {
            LinearGradient(colors: [PublicColor.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 16)
                .overlay(alignment: .top) { perforation.padding(.top, 4) }
                .allowsHitTesting(false)
        }
        .padding(.top, overlap)
        .background { Self.printedInk }
        .clipShape(shape)
        .shadow(color: PublicColor.black.opacity(0.45), radius: 9, y: 5)
        .padding(.horizontal, 12)
        .padding(.top, -overlap)
    }

    private var expanded: some View {
        VStack(alignment: .leading, spacing: 14) {
            printedCard
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 2) {
                    ForEach(0..<TodayPassTicket.rates.membershipDays, id: \.self) { day in
                        Capsule().fill(day < ticket.remainingInBlock ? Self.yellow : PublicColor.black.opacity(0.42))
                    }
                }
                .frame(height: 5)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(TodayFormat.number(ticket.polychromesRemaining)) to come")
                        .publicText(PublicTextStyle(15, .bold, expanded: true, maxScale: 1.3))
                    Spacer(minLength: 0)
                    Text("\(ticket.daysLeft) × \(TodayPassTicket.rates.membershipPolychromesPerDay)")
                        .publicText(PublicTextStyle(13, .semibold, tabular: true, color: Self.paperDetail))
                }
            }
            pullPill.frame(maxWidth: .infinity)
        }
        .padding(16)
        .publicSurface(.slab(shape: .rounded(PublicRadius.tile)))
        .contentShape(.rect(cornerRadius: 18))
        .padding(.top, tucked ? 12 : 0)
    }

    private var printedCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            daysLeft
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background { Self.printedInk }
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("INTER-KNOT · ENDS")
                        .publicText(PublicTextStyle(10, .semibold, tracking: 0.1, color: PublicColor.onLit))
                    Text(TodayFormat().weekdayMonthDay(ticket.expiresAt).uppercased())
                        .publicText(PublicTextStyle(15, .heavy, expanded: true, color: PublicColor.onLit))
                }
                Spacer(minLength: 0)
                seal.rotationEffect(.degrees(-8))
            }
            .padding(12)
            .background(Self.paperDetail)
            .overlay(alignment: .top) { perforation }
        }
        .clipShape(.rect(cornerRadius: PublicRadius.tile))
        .shadow(color: PublicColor.black.opacity(0.6), radius: 10, y: 6)
    }

    private var seal: some View { OLEDChromaSeal(ticket.seal(for: presentation)) }

    private var daysLeft: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text("\(ticket.daysLeft)")
                .publicText(PublicTextStyle(presentation == .peek ? 15 : 36, .heavy, expanded: true, tabular: true,
                                            color: Self.yellow, maxScale: 1.25))
            Text(ticket.daysLeft == 1 ? "DAY LEFT" : "DAYS LEFT")
                .publicText(PublicTextStyle(13, .heavy, expanded: true, tracking: 0.06, maxScale: 1.25))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    private var perforation: some View {
        Rectangle()
            .strokeBorder(PublicColor.black.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [1, 3]))
            .frame(height: 1)
    }

    private var pullPill: some View {
        Capsule().fill(PublicColor.white.opacity(0.42)).frame(width: 28, height: 3)
    }

    private static let purple = Color(rgba: 0x6A56E0FF)
    private static let yellow = Color(rgba: 0xFFE908FF)
    private static let paperDetail = Color(rgba: 0xEEE9FFFF)
    private static let printedInk = PublicSurface(shape: .rounded(0), paints: [
        .solid(purple),
        .stripes(angle: 60, color: PublicColor.white.opacity(0.09), from: 0, to: 0.34, period: 38),
    ])
}
