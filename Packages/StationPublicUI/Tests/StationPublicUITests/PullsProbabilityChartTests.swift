import StationCore
import SwiftUI
import Testing
@testable import StationPublicUI

struct PullsProbabilityChartTests {
    @Test(arguments: [true, false])
    func everyPullAndMilestoneUsesTheSelectedSimulation(cashback: Bool) async throws {
        var inputs = try await openScene(.pulls).inputs
        inputs.archive.plans.update(for: inputs.uid) { $0.setCashback(enabled: cashback) }
        let board = await PullsBoard(inputs)
        let odds = try #require(board.odds)
        let scale = PullsProbabilityScale(odds: odds)
        let rect = PullsProbabilityScale.plot(in: CGSize(width: 242, height: 162))
        let report = try board.simulation.planner.simulate(budget: board.wallet.now)
        let curve = cashback ? report.cashbackCDF : report.rawCDF
        #expect(scale.end == report.summary.hardCapPulls)
        #expect(odds.selectedCurve == curve)
        #expect(odds.goals.last?.milestones == (cashback ? report.summary.cashbackMilestones : report.summary.rawMilestones))
        #expect(odds.probability(at: board.wallet.now) == odds.now.probability)
        for (pulls, probability) in curve.enumerated() {
            let point = scale.point(pulls, probability: probability, in: rect)
            #expect(scale.pulls(at: point.x, in: rect) == pulls)
            #expect(abs((rect.maxY - point.y) / rect.height - probability) < 1e-12)
        }
        #expect(scale.pulls(at: rect.minX - 1, in: rect) == 0)
        #expect(scale.pulls(at: rect.maxX + 1, in: rect) == scale.end)
    }

    @Test func tinyChancesAndMissesDoNotRoundToCertainty() {
        #expect(PullsProbabilityScale.percent(0) == "0.0%")
        #expect(PullsProbabilityScale.percent(0.00001) == "<0.1%")
        #expect(PullsProbabilityScale.percent(0.99999) == ">99.9%")
        #expect(PullsProbabilityScale.percent(1) == "100.0%")
    }

    @Test func excessWalletKeepsTheEntireDistributionVisible() async throws {
        var inputs = try await openScene(.pulls).inputs
        let wallet = try #require(PullWallet(polychromes: .max, encryptedMasterTapes: .max, boopons: 0))
        inputs.archive.plans.update(for: inputs.uid) { $0.setWallet(wallet, at: america(12, 4, 9, 41)) }
        let board = await PullsBoard(inputs)
        let odds = try #require(board.odds)
        let scale = PullsProbabilityScale(odds: odds)
        #expect(scale.budgetBeyondCap)
        #expect(odds.now.budget == Int.max)
        #expect(scale.end == odds.raw.count - 1)
        let rect = PullsProbabilityScale.plot(in: CGSize(width: 242, height: 162))
        #expect(scale.point(odds.now.budget, probability: odds.now.probability, in: rect)
                == CGPoint(x: rect.maxX, y: rect.minY))
    }

    @Test func chartRendersAtCompactWidthWithLargerText() async throws {
        let board = await PullsBoard(try await openScene(.pulls).inputs)
        for size in [DynamicTypeSize.large, .accessibility3] {
            let renderer = ImageRenderer(content: PullsProbabilityChart(board: board)
                .dynamicTypeSize(size))
            renderer.proposedSize = ProposedViewSize(width: 288, height: nil)
            renderer.scale = 2
            let image = try #require(renderer.cgImage)
            #expect(image.width == 576)
            #expect(image.height > 324)
        }
    }
}
