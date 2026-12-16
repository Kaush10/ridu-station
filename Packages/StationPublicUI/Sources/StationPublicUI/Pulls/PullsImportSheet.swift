import StationDesignKit
import SwiftUI
import UniformTypeIdentifiers

struct PullsImportSheet: View {
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss
    @State private var choosingFile = false
    @State private var saveFailed = false
    @State private var reviewPity = false
    @State private var confirmsDiscard = false

    /// A finished read that exists only in this sheet. Its link is never kept, so losing it means reading again.
    private var unsaved: Bool { if case .preview = station.pullImport { true } else { false } }

    var body: some View {
        let board = PullsImportBoard(station.pullImport, inputs: station.inputs)
        StationDrawer(.fitted, spacing: 14,
                      dismissDisabled: unsaved || station.isSavingPullImport) {
            StationDrawerHeader(board.header) {
                if unsaved {
                    MetalKey("Cancel", compact: true) { confirmsDiscard = true }
                        .disabled(station.isSavingPullImport)
                        .confirmationDialog("Discard import?", isPresented: $confirmsDiscard, titleVisibility: .visible) {
                            Button("Discard pulls", role: .destructive) { dismiss() }
                            Button("Keep reviewing", role: .cancel) {}
                        } message: {
                            Text("New pulls won’t be saved to History.")
                        }
                } else if board.header == "Check account" {
                    MetalKey("Cancel", compact: true) { dismiss() }
                } else if board.key == .viewHistory {
                    MetalKey("Done", compact: true) { dismiss() }
                }
            }
            if board.showsLink {
                LabeledContent {
                    Text("Hidden").publicText(PullsStyle.muted)
                } label: {
                    Label("Signal Search link", systemImage: "link").publicText(PullsStyle.detail)
                }
                .padding(13)
                .publicSurface(.well(radius: 12))
            }
            PullsImportCard(board: board)
            if let handoff = board.handoff {
                VStack(alignment: .leading, spacing: 6) {
                    Label(handoff.title, systemImage: handoff.symbol)
                        .publicText(PullsStyle.cardTitle)
                        .fixedSize(horizontal: false, vertical: true)
                    if let detail = handoff.detail {
                        Text(detail)
                            .publicText(PullsStyle.detail)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if handoff.offersReview {
                        MetalKey("Review pity for Plan", fillsWidth: true) { reviewPity = true }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .publicSurface(.slab())
            }
            VStack(spacing: 8) {
                if saveFailed {
                    Text("Couldn’t save pulls. Try again.")
                        .publicText(PullsStyle.detail.colored(PublicColor.amber))
                }
                key(for: board)
                if let note = board.footnote {
                    Text(note)
                        .publicText(PullsStyle.muted)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                saveFailed = false
                station.importPullFile(url)
            case .failure(let error as CocoaError) where error.code == .userCancelled:
                break
            case .failure:
                station.pullImport = .fileError("Can’t open this file. Choose another export.")
            }
        }
        .sheet(isPresented: $reviewPity) { PullsPityTransferSheet() }
        .onDisappear { station.closeImport() }
        .sensoryFeedback(trigger: board.key) { previous, next in
            switch (previous, next) {
            case (.add, .viewHistory): PublicHaptics.success
            case (.stop, .add): PublicHaptics.selection
            case (.stop, .paste(let title)) where title != "Paste Signal Search link": PublicHaptics.warning
            default: nil
            }
        }
    }

    @ViewBuilder private func key(for board: PullsImportBoard) -> some View {
        switch board.key {
        case .paste(let title):
            Button("Choose UIGF file") { choosingFile = true }
                .buttonStyle(PublicKeyStyle(height: 52, label: PublicType.keyLabel))
                .accessibilityIdentifier("pulls.import.file")
            PullsPasteKey(title: title) { link in
                saveFailed = false
                station.importPulls(link)
            }
        case .add(let title):
            Button(station.isSavingPullImport ? "Saving pulls…" : title) {
                saveFailed = false
                Task {
                    await station.addImportedPulls()
                    saveFailed = unsaved
                }
            }
            .buttonStyle(PullsStyle.sheetKey(.lit, working: station.isSavingPullImport))
            .disabled(station.isSavingPullImport)
        case .stop:
            Button("Stop") { station.stopImport() }
                .buttonStyle(PullsStyle.sheetKey(.metal))
        case .viewHistory:
            Button("View history") { dismiss() }
                .buttonStyle(PullsStyle.sheetKey(.lit))
                .disabled(station.isSavingPullImport)
        }
    }
}

struct PullsPasteKey: View {
    let title: String
    let paste: @MainActor @Sendable (String) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let paste = paste
        let stacks = typeSize.publicStacks
        let layout = stacks ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 3) {
                Text("Private Signal Search link").publicText(PullsStyle.body)
                Text("Copy it on this iPhone, then tap Paste. \(PullsImportBoard.privateLinkNote)")
                    .publicText(PullsStyle.detail)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)

            // The system control hands over the clipboard only when tapped, and dims when it holds no text.
            PasteButton(payloadType: String.self) { @Sendable strings in
                guard let text = strings.first else { return }
                Task { @MainActor in paste(text) }
            }
            .labelStyle(.titleOnly)
            .controlSize(.large)
            .buttonBorderShape(.capsule)
            .tint(PublicColor.machined)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .fixedSize()
            .accessibilityLabel(title)
        }
        .padding(.leading, 13)
        .padding(.trailing, stacks ? 13 : 8)
        .padding(.vertical, 12)
        .frame(minHeight: 58)
        .publicSurface(.well(radius: PublicRadius.well))
    }
}

private struct PullsImportCard: View {
    let board: PullsImportBoard
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let figure = board.figure {
                if board.progress != nil {
                    Text("Pulls read").publicText(PullsStyle.kicker)
                } else {
                    Text(board.title).publicText(PullsStyle.kicker)
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    PublicFigure(PullsFormat.number(figure), style: PullsStyle.clockFigure)
                    if let label = board.figureLabel {
                        Text(label).publicText(PullsStyle.pullsUnit)
                    }
                }
                if board.progress != nil {
                    Label(board.title, systemImage: "arrow.down.circle").publicText(PullsStyle.detail)
                }
            } else {
                Text(board.title)
                    .publicText(PullsStyle.sectionTitle)
                    .accessibilityAddTraits(.isHeader)
            }
            if let meta = board.meta { Text(meta).publicText(PullsStyle.detail) }
            if let otherAccount = board.otherAccount {
                VStack(spacing: 0) {
                    if let account = board.account {
                        line("Selected account", value: account)
                        PullsHairline()
                    }
                    line("Import account", value: otherAccount)
                }
                .padding(.horizontal, 12)
                .publicSurface(.well(radius: 12))
            } else if let account = board.account {
                Label("UID \(account)", systemImage: "person.crop.circle")
                    .publicText(PullsStyle.detail)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .publicSurface(.well(radius: 12))
            }
            if let progress = board.progress { progressTrack(progress) }
            if !board.rows.isEmpty || !board.checks.isEmpty {
                VStack(spacing: 0) {
                    ForEach(board.rows) { row in
                        if row.id != board.rows.first?.id { PullsHairline() }
                        line(row.channel.pullsTitle, value: row.detail, active: row.active)
                    }
                    ForEach(board.checks, id: \.name) { check in
                        if check.name != board.checks.first?.name { PullsHairline() }
                        line(check.name, value: check.found ? "Found" : "Missing", active: check.found)
                    }
                }
                .padding(.horizontal, 12)
                .publicSurface(.well(radius: 12))
            }
            if let checkedAt = board.checkedAt { line("Last checked", value: checkedAt) }
            if let message = board.message {
                Text(message).publicText(PullsStyle.detail).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(board.steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(index + 1)").publicText(PullsStyle.number)
                    Text(step).publicText(PullsStyle.body).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(.slab())
    }

    private func line(_ label: String, value: String, active: Bool = false) -> some View {
        HStack {
            Text(label).publicText(PullsStyle.cardTitle)
            Spacer(minLength: 8)
            Text(value)
                .publicText(PullsStyle.detail.colored(active ? PullsStyle.green : PublicColor.detail))
                .multilineTextAlignment(.trailing)
        }
        .frame(minHeight: 38)
        .accessibilityElement(children: .combine)
    }

    private func progressTrack(_ progress: PullsImportBoard.Progress) -> some View {
        VStack(spacing: 7) {
            PullsMeter(fraction: progress.fraction, tone: .green)
                .animation(PublicMotion.unlessReduced(PublicMotion.fill, reduceMotion), value: progress.fraction)
            HStack {
                Text(progress.newest)
                Spacer()
                Text(progress.reached)
                Spacer()
                Text(progress.oldest)
            }
            .publicText(PullsStyle.caption)
        }
        .padding(10)
        .publicSurface(.well(radius: PublicRadius.iconWell))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(progress.reached.isEmpty ? "Reading history" : progress.reached)
    }
}
