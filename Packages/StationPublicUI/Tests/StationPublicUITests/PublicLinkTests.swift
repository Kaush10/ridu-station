import Foundation
import StationCore
import StationDesignKit
import SwiftUI
import Testing
@testable import StationPublicUI

struct PublicLinkTests {
    @Test func welcomeHandlesSignInAndUIDLinksOnceAndLeavesOtherRoutesForTheShell() throws {
        let navigation = PublicNavigation()
        for page in [PublicAccountPage.uid, .signIn] {
            navigation.open(try #require(PublicLink(path: "today?sheet=account&page=\(page.rawValue)")))
            #expect(navigation.takeWelcomePage(on: .today) == page)
            #expect(!navigation.hasSheet(on: .today))
        }
        navigation.presentSettings(on: .today)
        #expect(navigation.takeWelcomePage(on: .today) == nil)
        #expect(navigation.isShowingSettings(of: .today))
    }

    @Test func companionReferenceLinksOpenTheRequestedDrawer() {
        for (path, id) in [
            ("codex?sheet=agentKit&name=Nicole+Demara", "agentKit:Nicole Demara"),
            ("codex?sheet=shiyuFrontiers", "shiyuFrontiers:"),
            ("endgame?sheet=shiyuFrontiers&cycleId=2026-11-27", "shiyuFrontiers:2026-11-27"),
        ] {
            let link = PublicLink(path: path)
            #expect(link?.codexSheet?.id == id)
            if let link {
                #expect(PublicLink(url: link.url()) == link)
            }
        }
        let agent = AgentID(1031)
        let build = PublicLink(root: .agents, sheet: .build(agent, .kit))
        #expect(PublicLink(url: build.url()) == build)
    }

    @Test func pathsNameARootDetentAndSheet() {
        #expect(PublicLink(path: "today") == PublicLink(root: .today))
        #expect(PublicLink(path: "/pulls") == PublicLink(root: .pulls))
        #expect(PublicLink(path: "today?detent=medium&sheet=day&day=2026-12-01")
            == PublicLink(root: .today, detent: .medium, sheet: .day(day("2026-12-01"))))
        #expect(PublicLink(path: "today?sheet=day") == PublicLink(root: .today, sheet: .day(nil)))
        #expect(PublicLink(path: "today?sheet=event&event=All-New%20Program")
            == PublicLink(root: .today, sheet: .event("All-New Program")))
        #expect(PublicLink(path: "events?detent=expanded&sheet=event&event=Lost+in+a+Theatrical+Dream")
            == PublicLink(root: .events, detent: .expanded, sheet: .event("Lost in a Theatrical Dream")))
        #expect(PublicLink(path: "events?sheet=codes") == PublicLink(root: .events, sheet: .codes))
        #expect(PublicLink(path: "today?sheet=codes") == PublicLink(root: .today, sheet: .codes))
        #expect(PublicLink(path: "agents?sheet=account") == PublicLink(root: .agents, sheet: .account))
        #expect(PublicLink(path: "endgame?detent=medium&sheet=cycle&cycle=assault-1023")
            == PublicLink(root: .endgame, detent: .medium, sheet: .cycle(EndgameCycleRef(.assault, 1023))))
        #expect(PublicLink(path: "endgame?sheet=share") == PublicLink(root: .endgame, sheet: .share(nil)))
        #expect(PublicLink(path: "endgame?sheet=share&cycle=shiyu-62031")
            == PublicLink(root: .endgame, sheet: .share(EndgameCycleRef(.shiyu, 62031))))
        #expect(PublicLink(path: "endgame?sheet=season&mode=shiyu") == PublicLink(root: .endgame, sheet: .season(.shiyu)))
        #expect(PublicLink(path: "endgame?sheet=teams") == PublicLink(root: .endgame, sheet: .teams(nil)))
    }

    @Test func pullsSheetsNameTheirChannelOrTarget() throws {
        let lighter = try #require(PullTarget(agent: AgentID(1161), copy: .mindscape(0)))
        let laurel = try #require(PullTarget(agent: AgentID(1161), copy: .wEngine(refinement: 1)))
        #expect(PublicLink(path: "pulls?detent=medium") == PublicLink(root: .pulls, detent: .medium))
        #expect(PublicLink(path: "pulls?sheet=history") == PublicLink(root: .pulls, sheet: .pulls(.history(nil))))
        #expect(PublicLink(path: "pulls?sheet=history&channel=standard")
            == PublicLink(root: .pulls, sheet: .pulls(.history(.stable))))
        #expect(PublicLink(path: "pulls?sheet=history&channel=wEngine")
            == PublicLink(root: .pulls, sheet: .pulls(.history(.wEngine))))
        #expect(PublicLink(path: "pulls?sheet=import&paste=valid")
            == PublicLink(root: .pulls, sheet: .pulls(.importHistory), extras: ["paste": "valid"]))
        #expect(PublicLink(path: "pulls?sheet=markPulled&target=1161:M0")
            == PublicLink(root: .pulls, sheet: .pulls(.markPulled(lighter))))
        #expect(PublicLink(path: "pulls?sheet=markPulled&target=1161:W1")
            == PublicLink(root: .pulls, sheet: .pulls(.markPulled(laurel))))
        #expect(PublicLink(path: "pulls?sheet=addTarget") == PublicLink(root: .pulls, sheet: .pulls(.addTarget)))
        #expect(PublicLink(path: "pulls?sheet=wallet") == PublicLink(root: .pulls, sheet: .pulls(.wallet)))
        #expect(PublicLink(path: "pulls?sheet=targets") == PublicLink(root: .pulls, sheet: .pulls(.editTargets)))
        #expect(PublicLink(path: "pulls?sheet=account") == PublicLink(root: .pulls, sheet: .account))
        for broken in ["pulls?sheet=history&channel=limited", "pulls?sheet=markPulled&target=1161:M7",
                       "pulls?sheet=markPulled&target=Lighter", "pulls?sheet=cycle", "today?sheet=wallet"] {
            #expect(PublicLink(path: broken) == nil, "\(broken)")
        }
        #expect(PublicSheetRoute.pulls(.markPulled(lighter)).id == "pulls:markPulled:1161:M0")
        #expect(PublicSheetRoute.pulls(.history(.stable)).belongs(to: .pulls))
        #expect(!PublicSheetRoute.pulls(.wallet).belongs(to: .today))
    }

    @Test func agentsSheetsNameTheirAgents() {
        let yixuan = AgentID(1371)
        #expect(PublicLink(path: "agents?sheet=build&agent=1371&tab=discs")
            == PublicLink(root: .agents, sheet: .build(yixuan, .discs)))
        #expect(PublicLink(path: "agents?sheet=build&agent=1371") == PublicLink(root: .agents, sheet: .build(yixuan, .overview)))
        #expect(PublicLink(path: "agents?sheet=history&agent=1371") == nil)
        #expect(PublicLink(path: "agents?sheet=compare&agents=1371,1091") == nil)
        #expect(PublicLink(path: "agents?sheet=bangboo&bangboo=53001") == PublicLink(root: .agents, sheet: .bangboo(53001)))
        #expect(PublicLink(path: "agents?detent=expanded&sheet=domains")
            == PublicLink(root: .agents, detent: .expanded, sheet: .discDomains))
        #expect(PublicLink(path: "agents?sheet=share&agent=1371") == PublicLink(root: .agents, sheet: .shareBuild(yixuan)))
        #expect(PublicLink(path: "agents?search=Miyabi&attribute=Fire")
            == PublicLink(root: .agents, extras: ["search": "Miyabi", "attribute": "Fire"]))
    }

    @Test func agentsOptionsReadTheirKeysAndWriteThemBack() throws {
        let link = try #require(PublicLink(path: "agents?list=agents&sort=grade&attribute=Fire&search=Soldier%2011&select=1371,1091"))
        let options = AgentsLinkOptions(extras: link.extras)

        #expect(options == AgentsLinkOptions(list: .agents, sort: .grade, attribute: .fire, search: "Soldier 11",
                                             select: [AgentID(1371), AgentID(1091)]))
        #expect(options.extras == ["list": "agents", "sort": "grade", "attribute": "Fire",
                                   "search": "Soldier 11", "select": "1371,1091"])
        #expect(PublicLink(root: .agents, extras: options.extras) == link)
        #expect(AgentsLinkOptions(extras: options.extras) == options)
    }

    @Test func onlyALinkThatNamesASearchOpensTheField() throws {
        let searched = try #require(PublicLink(path: "agents?search=Miyabi&attribute=Fire"))
        let filtered = try #require(PublicLink(path: "agents?attribute=Fire"))

        #expect(AgentsLinkOptions(extras: searched.extras).opensSearch)
        #expect(!AgentsLinkOptions(extras: filtered.extras).opensSearch)
    }

    @Test func agentsOptionsDropWhatTheyCannotRead() {
        let options = AgentsLinkOptions(extras: ["list": "friends", "head": "stats", "sort": "name", "select": "1371,x,1091",
                                                 "paste": "valid"])

        #expect(options == AgentsLinkOptions(select: [AgentID(1371), AgentID(1091)]))
        #expect(options.extras == ["select": "1371,1091"])
        #expect(AgentsLinkOptions(extras: ["select": ""]).select == [])
        #expect(AgentsLinkOptions(extras: [:]).extras == [:])
    }

    @Test func agentsOptionsFilterAndSearchTheField() {
        let query = AgentSearchQuery(text: "Ell", tokens: [.specialty(.attack), .rank(.s), .built])

        let filtered = AgentsLinkOptions(sort: .changed, attribute: .ice).applied(to: query)
        #expect(filtered.tokens == [.attribute(.ice)])
        #expect(filtered.text == "Ell")

        let searched = AgentsLinkOptions(search: "Miyabi").applied(to: query)
        #expect(searched.text == "Miyabi")
        #expect(searched.tokens == [.specialty(.attack), .rank(.s), .built])
        #expect(AgentsLinkOptions(list: .bangboos).applied(to: query) == query)
    }

    @Test func agentsSheetsNeedWhatTheyShow() {
        #expect(PublicLink(path: "agents?sheet=build") == nil)
        #expect(PublicLink(path: "agents?sheet=build&agent=1371&tab=skills") == nil)
        #expect(PublicLink(path: "agents?sheet=compare&agents=1,2,3,4,5") == nil)
        #expect(PublicLink(path: "agents?sheet=bangboo&bangboo=penguin") == nil)
        #expect(PublicLink(path: "today?sheet=history&agent=1371") == nil)
    }

    @Test func sheetsOnlyOpenOnTheirRoot() {
        #expect(PublicLink(path: "endgame?sheet=codes") == nil)
        #expect(PublicLink(path: "events?sheet=day") == nil)
        #expect(PublicLink(path: "endgame?sheet=event") == nil)
        #expect(PublicLink(path: "today?sheet=season") == nil)
        #expect(PublicLink(path: "events?sheet=share") == nil)
    }

    @Test func malformedPathsHaveNoDestination() {
        #expect(PublicLink(path: "") == nil)
        #expect(PublicLink(path: "settings") == nil)
        #expect(PublicLink(path: "today?detent=huge") == nil)
        #expect(PublicLink(path: "today?sheet=receipts") == nil)
        #expect(PublicLink(path: "today?sheet=day&day=2026-13-40") == nil)
        #expect(PublicLink(path: "endgame?sheet=cycle&cycle=abyss-7") == nil)
        #expect(PublicLink(path: "endgame?sheet=teams&mode=hollow") == nil)
    }

    @Test func appURLsCarryThePath() throws {
        let url = try #require(URL(string: "ridustation://public/events?detent=medium&sheet=codes"))
        #expect(PublicLink(url: url) == PublicLink(root: .events, detent: .medium, sheet: .codes))
        #expect(PublicLink(url: try #require(URL(string: "ridustation://today"))) == nil)
        #expect(PublicLink(url: try #require(URL(string: "https://public/today"))) == nil)
    }

    @Test func defaultAndCustomSchemesRoundTripWithQueryParameters() throws {
        #expect(PublicLink.defaultScheme == "ridustation")
        #expect(EnvironmentValues().publicLinkScheme == "ridustation")
        #expect(PublicLink.url(to: .endgame).absoluteString == "ridustation://public/endgame")
        #expect(PublicLink.url(to: .endgame, scheme: "zzz").absoluteString == "zzz://public/endgame")

        let target = try #require(PullTarget(agent: AgentID(1161), copy: .wEngine(refinement: 1)))
        let links: [PublicLink] = [
            PublicLink(root: .today),
            PublicLink(root: .today, detent: .medium, sheet: .day(day("2026-12-01"))),
            PublicLink(root: .events, detent: .expanded, sheet: .event("All-New Program + Bonus")),
            PublicLink(root: .endgame, detent: .medium, sheet: .cycle(EndgameCycleRef(.assault, 1023))),
            PublicLink(root: .agents, sheet: .build(AgentID(1371), .discs), extras: ["search": "Soldier 11", "sort": "grade"]),
            PublicLink(root: .pulls, sheet: .pulls(.markPulled(target)), extras: ["paste": "valid"]),
            PublicLink(root: .pulls, showsSettings: true),
            PublicLink(root: .codex, codexSheet: .bossDossier(bossName: "Dead End Butcher", cycleId: "1023", tab: .bossIntel)),
            PublicLink(root: .codex, codexSheet: .wEngine(id: 14119, name: "Brimstone")),
            PublicLink(root: .endgame, codexSheet: .stageBuffs(cycleId: "62031")),
        ]

        for scheme in [PublicLink.defaultScheme, "zzz"] {
            for link in links {
                let encoded = link.url(scheme: scheme)
                #expect(encoded.scheme == scheme)
                #expect(encoded.host() == "public")
                #expect(PublicLink(url: encoded, scheme: scheme) == link)
            }
        }

        let customURL = PublicLink(root: .events, detent: .medium, sheet: .codes).url(scheme: "zzz")
        #expect(PublicLink(url: customURL) == nil)
        #expect(PublicLink(url: customURL, scheme: "zzz") == PublicLink(root: .events, detent: .medium, sheet: .codes))
        #expect(PublicLink(url: try #require(URL(string: "ZZZ://public/codex?sheet=buffs")), scheme: "zzz")
            == PublicLink(root: .codex, codexSheet: .stageBuffs(cycleId: nil)))
        #expect(PublicLink(url: PublicLink.url(to: .today), scheme: "zzz") == nil)
        #expect(PublicLink(url: customURL, scheme: "") == nil)
    }

    @Test func navigationRemembersEachRootsDetentAndSheet() {
        let navigation = PublicNavigation()
        navigation.open(PublicLink(root: .events, detent: .medium, sheet: .codes))
        navigation.open(PublicLink(root: .today, sheet: .account))

        #expect(navigation.detent(of: .events) == .medium)
        #expect(navigation.detent(of: .today) == .compact)
        #expect(navigation.sheet(of: .events) == .codes)
        #expect(navigation.sheet(of: .today) == .account)

        navigation.open(PublicLink(root: .events))
        #expect(navigation.sheet(of: .events) == nil)
        #expect(navigation.detent(of: .events) == .medium)
    }

    @Test func codexAndEndgameCompanionLinksReplaceSheetsWithoutStacking() {
        #expect(PublicLink(path: "codex") == PublicLink(root: .codex))
        #expect(PublicLink(path: "codex?sheet=boss&boss=Dead+End+Butcher&tab=bossIntel")
            == PublicLink(root: .codex, codexSheet: .bossDossier(bossName: "Dead End Butcher", tab: .bossIntel)))
        #expect(PublicLink(path: "codex?sheet=wEngine&id=14119")
            == PublicLink(root: .codex, codexSheet: .wEngine(id: 14119, name: "")))
        #expect(PublicLink(path: "codex?sheet=driveDisc&id=32700")
            == PublicLink(root: .codex, codexSheet: .driveDisc(id: 32700, name: "")))
        #expect(PublicLink(path: "endgame?sheet=buffs")
            == PublicLink(root: .endgame, codexSheet: .stageBuffs(cycleId: nil)))
        #expect(PublicLink(path: "today?sheet=boss&boss=Pompey") == nil)
        #expect(PublicLink(path: "endgame?sheet=wEngine&id=14119") == nil)

        let navigation = PublicNavigation()
        navigation.present(.cycle(EndgameCycleRef(.assault, 1023)), on: .endgame)
        #expect(navigation.sheet(of: .endgame) == .cycle(EndgameCycleRef(.assault, 1023)))
        #expect(navigation.codexSheet(of: .endgame) == nil)

        navigation.present(.bossDossier(bossName: "Dead End Butcher", tab: .thisCycle), on: .endgame)
        #expect(navigation.sheet(of: .endgame) == nil)
        #expect(navigation.codexSheet(of: .endgame) == .bossDossier(bossName: "Dead End Butcher", tab: .thisCycle))

        navigation.present(.stageBuffs(cycleId: nil), on: .endgame)
        #expect(navigation.codexSheet(of: .endgame) == .stageBuffs(cycleId: nil))
    }

    @Test func aTopDrawerJumpPresentsItsSheetOnceTheClosingHeadHasLanded() async throws {
        let navigation = PublicNavigation()
        let buffs = CodexSheetRoute.stageBuffs(cycleId: nil)
        let jump = { (reduceMotion: Bool) in
            navigation.jump(from: .codex, reduceMotion: reduceMotion) { navigation.present(buffs, on: .codex) }
        }

        #expect(jump(false) == nil)
        #expect(navigation.codexSheet(of: .codex) == buffs)

        navigation.present(nil as CodexSheetRoute?, on: .codex)
        navigation.setDetent(.expanded, of: .codex)
        let jumped = ContinuousClock.now
        let landing = try #require(jump(false))
        #expect(navigation.detent(of: .codex) == .compact)
        #expect(navigation.codexSheet(of: .codex) == nil)
        await landing.value
        #expect(navigation.codexSheet(of: .codex) == buffs)
        #expect(jumped.duration(to: .now) >= .seconds(PublicMotion.headLanding(reduceMotion: false)))

        navigation.present(nil as CodexSheetRoute?, on: .codex)
        navigation.setDetent(.expanded, of: .codex)
        let reopened = try #require(jump(false))
        navigation.setDetent(.medium, of: .codex)
        await reopened.value
        #expect(navigation.detent(of: .codex) == .medium)
        #expect(navigation.codexSheet(of: .codex) == nil)

        navigation.setDetent(.expanded, of: .codex)
        #expect(jump(true) == nil)
        #expect(navigation.detent(of: .codex) == .compact)
        #expect(navigation.codexSheet(of: .codex) == buffs)
    }

    @Test func aJumpStillLandingGivesWayToALinkOrASheetThatArrivesFirst() async throws {
        let navigation = PublicNavigation()
        let buffs = CodexSheetRoute.stageBuffs(cycleId: nil)
        let butcher = CodexSheetRoute.bossDossier(bossName: "Dead End Butcher", tab: .thisCycle)
        let jump = { navigation.jump(from: .codex, reduceMotion: false) { navigation.present(buffs, on: .codex) } }

        navigation.setDetent(.expanded, of: .codex)
        let linked = try #require(jump())
        navigation.open(PublicLink(root: .codex))
        await linked.value
        #expect(navigation.codexSheet(of: .codex) == nil)

        navigation.setDetent(.expanded, of: .codex)
        let tapped = try #require(jump())
        navigation.present(butcher, on: .codex)
        await tapped.value
        #expect(navigation.codexSheet(of: .codex) == butcher)

        navigation.present(nil as CodexSheetRoute?, on: .codex)
        navigation.setDetent(.expanded, of: .codex)
        let left = try #require(jump())
        navigation.dropJump()
        await left.value
        #expect(navigation.codexSheet(of: .codex) == nil)
    }

    @Test func aPageSwitchJumpSwitchesOnceTheHeadLandsAndTellsTheTileWhenItIsDropped() async throws {
        let navigation = PublicNavigation()
        var switched: [String] = []
        var dropped: [String] = []
        let jump = { (name: String) in
            navigation.jump(from: .codex, reduceMotion: false, dropped: { dropped.append(name) }) { switched.append(name) }
        }

        navigation.setDetent(.expanded, of: .codex)
        let landed = try #require(jump("discs"))
        navigation.dropJump(from: .agents)
        #expect(switched.isEmpty)
        await landed.value
        #expect(switched == ["discs"])
        #expect(dropped.isEmpty)

        navigation.setDetent(.medium, of: .codex)
        let reopened = try #require(jump("bosses"))
        navigation.setDetent(.medium, of: .codex)
        await reopened.value
        #expect(switched == ["discs"])
        #expect(dropped == ["bosses"])

        navigation.setDetent(.expanded, of: .codex)
        let replaced = try #require(jump("engines"))
        navigation.setDetent(.expanded, of: .codex)
        let latest = try #require(jump("agents"))
        await replaced.value
        await latest.value
        #expect(switched == ["discs", "agents"])
        #expect(dropped == ["bosses", "engines"])
    }

    @Test func aHeadReopenedAndClosedBeforeTheLandingDropsTheTileJump() async throws {
        let navigation = PublicNavigation()
        let fill = CodexSwitchFill()
        var switched: [CodexCategory] = []
        let jump = { (next: CodexCategory) in
            fill.jump(to: next, on: navigation, reduceMotion: false) { switched.append(next) }
        }

        navigation.setDetent(.expanded, of: .codex)
        let stale = try #require(jump(.driveDiscs))
        #expect(fill.category == .driveDiscs)
        #expect(fill.taps == 1)
        navigation.setDetent(.medium, of: .codex)
        navigation.setDetent(.compact, of: .codex)
        await stale.value
        #expect(switched.isEmpty)
        #expect(fill.category == nil)

        navigation.setDetent(.expanded, of: .codex)
        let landed = try #require(jump(.bangboos))
        await landed.value
        #expect(switched == [.bangboos])
        #expect(fill.category == nil)
        #expect(fill.taps == 2)
    }
}
