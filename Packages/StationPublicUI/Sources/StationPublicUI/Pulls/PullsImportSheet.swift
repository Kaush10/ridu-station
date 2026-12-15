import StationCore
import StationDesignKit
import SwiftUI

struct PullsImportSheet: View {
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss
    @State private var pasted = false
    @State private var saveFailed = false

    var body: some View {
        let board = PullsImportBoard(station.pullImport, inputs: station.inputs)
        StationDrawer(.heroPeek, prefersFull: station.pullImport.isReading,
                      dismissDisabled: station.isSavingPullImport) {
            StationDrawerHeader("Sync Signal Search")
            HStack(spacing: 10) {
                Image(systemName: "link")
                    .fixedPublicFont(.symbol(14, .medium))
                    .foregroundStyle(PublicColor.muted)
                Text(board.field)
                    .publicText(board.fieldIsEmpty ? PullsStyle.detail.colored(PublicColor.faint) : PullsStyle.detail)
                    .lineLimit(1)
                    .truncationMode(.head)
                    .frame(maxWidth: .infinity, alignment: .leading)
                PullsPasteKey(title: "Paste", prominent: false, paste: paste)
                    .disabled(station.pullImport.isReading || station.isSavingPullImport)
            }
            .padding(.leading, 14)
            .padding(.trailing, 6)
            .frame(minHeight: 48)
            .publicSurface(.well(radius: 14))
            PullsImportCard(board: board)
            switch board.key {
            case .paste(let title):
                PullsPasteKey(title: title, prominent: true, paste: paste)
            case .add(let title):
                if saveFailed {
                    Text("Couldn’t add these pulls to the archive. Try again.")
                        .publicText(PullsStyle.detail.colored(PublicColor.amber))
                }
                Button(station.isSavingPullImport ? "Saving pulls…" : title) {
                    saveFailed = false
                    Task {
                        await station.addImportedPulls()
                        if case .added = station.pullImport {
                            StationSound.play(.latch)
                            dismiss()
                        } else if case .preview = station.pullImport {
                            StationSound.play(.softError)
                            saveFailed = true
                        }
                    }
                }
                .buttonStyle(PullsStyle.sheetKey(.lit, working: station.isSavingPullImport))
                .disabled(station.isSavingPullImport)
            case .stop:
                Button("Stop") {
                    pasted = false
                    station.stopImport()
                }
                .buttonStyle(PullsStyle.sheetKey(.metal))
            case .done:
                Button(station.isSavingPullImport ? "Refreshing profile…" : "Done") { dismiss() }
                    .buttonStyle(PullsStyle.sheetKey(.lit, working: station.isSavingPullImport))
                    .disabled(station.isSavingPullImport)
            }
            Text(board.footnote)
                .publicText(PullsStyle.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .onDisappear { station.closeImport() }
        .onChange(of: station.pullImport) { previous, next in
            if pasted, previous.isReading, case .failed = next { StationSound.play(.softError) }
        }
        .sensoryFeedback(trigger: board.key) { _, key in
            guard pasted else { return nil }
            switch key {
            case .add: return PublicHaptics.selection
            case .done: return board.lamp == .green ? PublicHaptics.success : PublicHaptics.warning
            case .paste:
                if board.lamp == .red { return PublicHaptics.failure }
                return board.lamp == .amber ? PublicHaptics.warning : nil
            case .stop: return nil
            }
        }
        .sensoryFeedback(PublicHaptics.failure, trigger: saveFailed) { _, failed in failed }
    }

    private func paste(_ link: String) {
        guard !station.pullImport.isReading, !station.isSavingPullImport else { return }
        pasted = true
        saveFailed = false
        station.importPulls(link)
    }
}

/// The system paste key: reads the clipboard only when tapped, with no paste prompt.
private struct PullsPasteKey: View {
    let title: String
    let prominent: Bool
    let paste: @MainActor @Sendable (String) -> Void

    var body: some View {
        let paste = paste
        PasteButton(payloadType: String.self) { @Sendable strings in
            guard let text = strings.first else { return }
            Task { @MainActor in paste(text) }
        }
        .labelStyle(.titleOnly)
        .buttonBorderShape(.capsule)
        .tint(prominent ? PublicColor.white : PublicColor.machined)
        .controlSize(prominent ? .large : .regular)
        .buttonSizing(prominent ? .flexible : .fitted)
        .frame(maxWidth: prominent ? .infinity : nil)
        .accessibilityLabel(title)
    }
}

private struct PullsImportCard: View {
    let board: PullsImportBoard
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 8) {
                lamp
                Text(board.title).publicText(PullsStyle.cardTitle)
                Spacer(minLength: 8)
                if let meta = board.meta { Text(meta).publicText(PullsStyle.muted) }
            }
            if let message = board.message {
                Text(message).publicText(PullsStyle.detail).fixedSize(horizontal: false, vertical: true)
            }
            if !board.steps.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(board.steps.enumerated()), id: \.offset) { index, step in
                        if index > 0 { PullsHairline() }
                        HStack(spacing: 14) {
                            Text("\(index + 1)").publicText(PullsStyle.number).frame(width: 12)
                            Text(step).publicText(PullsStyle.body)
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: 40)
                    }
                }
            }
            if !board.checks.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(board.checks.enumerated()), id: \.offset) { index, check in
                        if index > 0 { PullsHairline() }
                        HStack {
                            Text(check.name).publicText(PullsStyle.cardTitle)
                            Spacer(minLength: 8)
                            Text(check.found ? "found" : "missing")
                                .publicText(PullsStyle.muted.colored(check.found ? PullsStyle.green : PublicColor.muted))
                        }
                        .frame(minHeight: 40)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.horizontal, 12)
                .publicSurface(.well(radius: 12))
            }
            if let progress = board.progress {
                VStack(spacing: 6) {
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
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Read back to")
                .accessibilityValue(progress.reached)
            }
            if !board.rows.isEmpty {
                VStack(spacing: 0) {
                    ForEach(board.rows, id: \.self) { row in
                        PullsHairline()
                        HStack {
                            Text(row.title).publicText(PullsStyle.body.colored(row.active ? PublicColor.text
                                : PublicColor.detail))
                            Spacer(minLength: 8)
                            Text(row.state)
                                .publicText(PullsStyle.muted.colored(row.active ? PullsStyle.green : PublicColor.muted))
                                .fontWeight(row.active ? .bold : .regular)
                        }
                        .frame(minHeight: 40)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            if !board.columns.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(board.columns, id: \.self) { column in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(column.title).publicText(PullsStyle.caption)
                            PublicFigure(column.figure, style: PullsStyle.pullsFigure.colored(column.figure == "0"
                                ? PublicColor.faint : PublicColor.text))
                            Text(column.detail)
                                .publicText(PullsStyle.caption.colored(column.lit ? PullsStyle.green : PublicColor.muted))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            if let change = board.change {
                VStack(spacing: 14) {
                    PullsHairline()
                    HStack(spacing: 12) {
                        if let name = change.name {
                            AgentsPortrait(name: name, art: change.art, attribute: change.attribute, radius: 11,
                                           monogram: 13)
                                .frame(width: 40, height: 40)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(change.title).publicText(PullsStyle.cardTitle)
                            Text(change.detail).publicText(PullsStyle.muted).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(16)
        .publicSurface(.slab())
    }

    @ViewBuilder private var lamp: some View {
        switch board.lamp {
        case .spinning: PublicLoadingIndicator("Reading Signal Search history")
        case .green: PullsDot(color: PullsStyle.green)
        case .amber: PullsDot(color: PullsStyle.amber)
        case .red: PullsDot(color: PullsStyle.red)
        case .unlit: PullsDot(color: PublicColor.unlit)
        }
    }
}
