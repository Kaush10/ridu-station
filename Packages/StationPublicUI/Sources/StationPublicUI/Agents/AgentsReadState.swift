import StationCore
import StationDesignKit
import SwiftUI

extension PublicInputs {
    var readingRoster: Bool {
        uid != nil && roster?.agents == nil && roster?.showcase == nil
            && (agentReads.isReading || (account.isLinked && isReading))
    }

    var showcaseFailure: EnkaError? {
        guard uid != nil, !account.isLinked, roster?.showcase == nil else { return nil }
        return agentReads.showcaseError
    }

    var readingBangboos: Bool {
        account.isLinked && isReading && roster?.bangboos == nil
    }

    var readingEquipment: Bool {
        uid != nil && agentReads.isReading && roster?.buildsReadAt == nil
    }

    var equipmentUnavailable: Bool {
        (agentReads.buildsError != nil || showcaseFailure != nil) && roster?.buildsReadAt == nil
    }

    @MainActor var canRetryEquipment: Bool {
        guard uid != nil, equipmentUnavailable, !agentReads.isReading else { return false }
        if !account.isLinked {
            guard let failure = showcaseFailure else { return false }
            return failure != .invalidUID && failure != .playerNotFound
        }
        if case .paused = gate { return false }
        guard let error = agentReads.buildsError else { return false }
        return AgentsFormat.buildsError(error).action == .retry
    }

    func readingBuild(_ id: AgentID) -> Bool {
        agentReads.readingAgents.contains(id)
            || (readingEquipment && roster?.agents?.value.contains { $0.id == id } == true)
    }
}

struct AgentReadingRow: View {
    let label: String

    var body: some View {
        HStack(spacing: 12) {
            PublicLoadingIndicator(label)
            VStack(alignment: .leading, spacing: 7) {
                PublicLoadingLine(height: 14)
                PublicLoadingLine(width: 96, height: 9)
            }
            .frame(maxWidth: 180, alignment: .leading)
        }
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
    }
}

struct AgentsReadSlab: View {
    let state: AgentsLoadState.Roster
    let kits: Int
    let present: (PublicSheetRoute) -> Void

    @Environment(PublicStation.self) private var station
    private var reading: Bool { state == .firstRead }
    private var showsTab: Bool { reading || !station.inputs.account.isLinked }
    private var source: String {
        guard station.inputs.uid != nil else { return "BUILDS · NOT LINKED" }
        return station.inputs.account.isLinked ? "HOYOLAB" : "SHOWCASE"
    }

    private var heading: String {
        switch state {
        case .unread: "Roster not read yet"
        case .emptyRoster: "No agents on this account yet"
        case .emptyShowcase: "Your showcase is empty"
        default: station.inputs.uid == nil ? "Grade your own builds" : "Showcase not read yet"
        }
    }

    private var detail: String {
        switch state {
        case .emptyRoster: "Browse agent kits below. Refresh after you recruit an agent."
        case .emptyShowcase: station.inputs.account.isLinked
            ? "Add agents to your in-game showcase or refresh to see your full roster."
            : "Add agents to your in-game showcase or sign in to HoYoLAB to see your full roster."
        case .unread: "Refresh your roster or check your HoYoLAB connection in Account."
        default: station.inputs.uid == nil
            ? "Add a UID to read your showcase, or sign in to HoYoLAB for the full roster."
            : "Check your UID in Account or link HoYoLAB for your full roster."
        }
    }

    var body: some View {
        Group {
            if state == .emptyShowcase {
                StationGlyphCard(systemName: "person.crop.square", minimumDisplay: 104, title: heading, message: detail) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) { accountKeys }
                        VStack(spacing: 10) { accountKeys }
                    }
                }
            } else {
                deck
            }
        }
        .padding(.horizontal, PublicMetric.gutter)
        .padding(.top, AgentsOnDeckLayout.slabTop)
    }

    @ViewBuilder
    private var accountKeys: some View {
        if station.inputs.uid != nil {
            if station.inputs.account.isLinked {
                Button {
                    Task { await station.retryReads() }
                } label: {
                    if station.inputs.isReading {
                        PublicLoadingIndicator("Refreshing agents")
                    } else {
                        Text("Refresh")
                    }
                }
                .buttonStyle(.publicKey(.metal, fillsWidth: true))
                .disabled(station.inputs.isReading)
            } else {
                Button("HoYoLAB sign-in") { present(.accountPage(.signIn)) }
                    .buttonStyle(.publicKey(.lit, fillsWidth: true))
                    .frame(minWidth: state == .emptyShowcase ? 186 : nil)
            }
            Button("Account") { present(.account) }
                .buttonStyle(.publicKey(.metal, fillsWidth: true))
        } else {
            Button("Add UID") { present(.accountPage(.uid)) }
                .buttonStyle(.publicKey(.lit, fillsWidth: true))
            Button("HoYoLAB sign-in") { present(.accountPage(.signIn)) }
                .buttonStyle(.publicKey(.metal, fillsWidth: true))
        }
    }

    private var deck: some View {
        VStack(spacing: -AgentsOnDeckLayout.tuck) {
            AgentsSlab {
                screen
            } controls: {
                if reading {
                    HStack(spacing: 14) {
                        bar(96, 22)
                        divider
                        bar(40, 14)
                        divider
                        bar(40, 14)
                        divider
                        Circle().fill(PublicColor.white.opacity(0.06)).frame(width: 30, height: 30)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 6)
                } else {
                    HStack(spacing: 8) { accountKeys }
                }
            }
            .zIndex(1)
            if showsTab {
                AgentsTuckedTab(tab: AgentsDeckTab(lockedWhileReading: reading)) { present(.accountPage(.signIn)) }
                    .accessibilityHidden(reading)
                    .allowsHitTesting(!reading)
            }
        }
        .modifier(AgentsDeckFit(height: AgentsOnDeckLayout.slabHeight + (showsTab ? AgentsOnDeckLayout.peek : 0)))
    }

    private var divider: some View {
        PublicColor.white.opacity(0.08).frame(width: 1, height: 28)
    }

    private func bar(_ width: CGFloat, _ height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: height > 20 ? PublicRadius.loadingBar : PublicRadius.placeholder).fill(PublicColor.white.opacity(0.06))
            .frame(width: width, height: height)
    }

    private var screen: some View {
        RadialGradient(stops: [.init(color: Color(rgba: 0x34312AFF), location: 0),
                               .init(color: PublicColor.crtGlow, location: 0.58),
                               .init(color: PublicColor.crtInk, location: 1)],
                       center: UnitPoint(x: 0.72, y: 0.38), startRadius: 0, endRadius: hypot(334 * 0.72, 184 * 0.62))
            .frame(width: 334, height: 184)
            .crtGlass(radius: 10, depth: .deck)
            .overlay(alignment: .top) {
                LinearGradient(colors: [PublicColor.crtInk.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 48)
            }
            .overlay(alignment: .top) {
                HStack(spacing: 8) {
                    Circle().fill(reading ? PublicColor.liveGreen : PublicColor.lampOff)
                        .frame(width: 7, height: 7)
                        .publicCastShadow(PublicColor.liveGreen.opacity(reading ? 0.7 : 0), radius: 3, shape: .capsule)
                    Text(reading ? "READING HOYOLAB" : station.inputs.uid == nil ? "NO ACCOUNT" : "AGENTS")
                    Spacer()
                    if !reading { Text("\(kits) KITS") }
                }
                .fixedPublicFont(.lcd(12, .medium)).tracking(0.96)
                .foregroundStyle(reading ? PublicColor.onAirPhosphor : PublicColor.muted)
                .padding(.horizontal, 14).padding(.top, 12)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: reading ? 8 : 6) {
                    if reading {
                        RoundedRectangle(cornerRadius: PublicRadius.indicator).fill(PublicColor.lcdInk.opacity(0.12)).frame(width: 92, height: 8)
                        bar(168, 30)
                        bar(120, 10)
                    } else {
                        Text(source).fixedPublicFont(.lcd(10, .medium)).tracking(1.4)
                            .foregroundStyle(PublicColor.white.opacity(0.5))
                        Text(heading).publicText(PublicTextStyle(22, .bold, tracking: -0.01)).minimumScaleFactor(0.8)
                        Text(detail)
                            .publicText(PublicTextStyle(14, color: PublicColor.detail)).lineSpacing(2)
                    }
                }
                .padding(16)
            }
    }
}

struct AgentsReadingDeck: View {
    let layout: CodexListLayout
    let present: (PublicSheetRoute) -> Void

    var body: some View {
        LazyVStack(spacing: 0, pinnedViews: .sectionHeaders) {
            AgentsReadSlab(state: .firstRead, kits: 0, present: present)
                .padding(.bottom, layout == .gallery ? 8 : 16)
            Section {
                if layout == .gallery {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        ForEach(0..<9, id: \.self) { tile($0) }
                    }
                    .padding(.top, DeckBand.lead)
                    .padding(.horizontal, PublicMetric.gutter)
                } else {
                    ForEach(0..<7, id: \.self) { row($0) }
                }
            } header: {
                DeckHeader(section: DeckSection(id: "reading", title: "Agents", count: "—", icon: nil, cards: []),
                           lanes: DeckKind.agents.lanes, showsLanes: layout == .ledger, chrome: .kits)
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Reading agents from HoYoLAB")
    }

    private func bar(_ width: CGFloat, _ height: CGFloat, _ opacity: Double) -> some View {
        RoundedRectangle(cornerRadius: PublicRadius.placeholder).fill(PublicColor.white.opacity(opacity)).frame(width: width, height: height)
    }

    // Paper prints the reflection on the second and third placeholders. It never moves.
    private func placeholder(_ index: Int, radius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius).fill(PublicColor.recess)
            .overlay {
                if index == 1 || index == 2 {
                    RoundedRectangle(cornerRadius: radius).fill(LinearGradient(
                        stops: [.init(color: PublicColor.recess, location: 0.2),
                                .init(color: Color(rgba: 0x22242AFF), location: 0.45),
                                .init(color: PublicColor.recess, location: 0.7)],
                        startPoint: UnitPoint(x: 0, y: 0.27), endPoint: UnitPoint(x: 1, y: 0.73)))
                }
            }
            .overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(PublicColor.white.opacity(0.06)) }
    }

    private func tile(_ index: Int) -> some View {
        placeholder(index, radius: PublicRadius.tile)
            .aspectRatio(118.0 / 178, contentMode: .fit)
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 6) {
                    bar(76, 12, 0.08)
                    bar(48, 10, 0.05)
                }
                .padding(.horizontal, 6).padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(PublicColor.white.opacity(0.04), in: .rect(cornerRadius: 14))
                .padding(4)
            }
    }

    private func row(_ index: Int) -> some View {
        HStack(spacing: 12) {
            placeholder(index, radius: PublicRadius.lcd).frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 7) {
                bar(84, 12, 0.08)
                bar(58, 9, 0.05)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            bar(22, 12, 0.06)
            bar(22, 12, 0.06)
            bar(46, 10, 0.05)
            bar(34, 14, 0.08)
        }
        .frame(height: 56)
        .padding(.horizontal, PublicMetric.gutter + 4)
    }
}
