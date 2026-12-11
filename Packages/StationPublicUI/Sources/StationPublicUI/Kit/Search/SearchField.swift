import StationCore
import StationDesignKit
import SwiftUI

enum StationSearchEdit<Token> {
    case select(Token)
    case remove(Token)
    case clear
    /// Return and the close circle: editing ends, the text and tokens stay.
    case end
    case dictate
}

enum SearchFieldStyle {
    static let text = PublicTextStyle(17)
    static let height: CGFloat = 48
    static let leading: CGFloat = 16
    static let micTrailing: CGFloat = 16
    static let clearTrailing: CGFloat = 14
    static let gap: CGFloat = 8
    static let glyph: CGFloat = 18
    static let mic = CGSize(width: 14, height: 20)
    static let closeGlyph: CGFloat = 16
    static let closeStroke: CGFloat = 2
    static let tokenHeight: CGFloat = 30
    static let tokenGap: CGFloat = 6
    static let tokenIconGap: CGFloat = 5
    static let rankGap: CGFloat = 6
    static let rankStamp: CGFloat = 18
    static let rankRadius: CGFloat = 5
    static let rankRing: CGFloat = 1.5
    static let rankLetter = PublicTextStyle(11, .black, maxScale: 1)
    static let tokenLeading: CGFloat = 6
    static let tokenTrailing: CGFloat = 10
    static let textLeading: CGFloat = 2
    static let rowGap: CGFloat = 10
    /// The idle bar is 118 tall with the 34 pt home indicator inset, so the fade starts 36 above the field.
    static let idleTop: CGFloat = 36
    static let focusedTop: CGFloat = 24
    static let keyboardGap: CGFloat = 10
    static let tapOutset: CGFloat = 12
}

/// The search field at the foot of a page: tokens and text in one glass capsule, the mic or clear button at its end,
/// and a close circle beside it while editing.
struct StationSearchBar<Token: SearchToken>: View {
    let prompt: String
    @Binding var text: String
    let tokens: [Token]
    let selected: Token?
    @Binding var focused: Bool
    let dictation: StationDictation
    let title: (Token) -> String
    let icon: (Token) -> SearchTokenIcon
    let edit: (StationSearchEdit<Token>) -> Void
    let backspace: () -> Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glass
    @State private var height: CGFloat = 0

    var body: some View {
        GlassEffectContainer(spacing: SearchFieldStyle.rowGap) {
            HStack(spacing: SearchFieldStyle.rowGap) {
                field
                if focused { close }
            }
        }
        .padding(.horizontal, PublicMetric.gutter)
        .padding(.top, focused ? SearchFieldStyle.focusedTop : SearchFieldStyle.idleTop)
        .padding(.bottom, focused ? SearchFieldStyle.keyboardGap : 0)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .background { veil }
        .animation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion), value: focused)
    }

    private var showsMic: Bool {
        (text.isEmpty && tokens.isEmpty) || dictation.isListening
    }

    private var field: some View {
        HStack(spacing: SearchFieldStyle.gap) {
            Image(systemName: "magnifyingglass")
                .resizable()
                .scaledToFit()
                .frame(width: SearchFieldStyle.glyph, height: SearchFieldStyle.glyph)
                .foregroundStyle(PublicColor.detail)
                .accessibilityHidden(true)
            ScrollView(.horizontal) {
                HStack(spacing: SearchFieldStyle.tokenGap) {
                    ForEach(tokens, id: \.self) { token in
                        SearchFieldToken(title: title(token), icon: icon(token), isSelected: token == selected,
                                         select: { focused = true; edit(.select(token)) },
                                         remove: { edit(.remove(token)) })
                    }
                    SearchTextInput(text: $text, focused: $focused, label: prompt, prompt: tokens.isEmpty ? prompt : "",
                                    backspace: backspace, submit: { edit(.end) })
                        .padding(.leading, tokens.isEmpty ? 0 : SearchFieldStyle.textLeading)
                }
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .defaultScrollAnchor(.leading, for: .alignment)
            .defaultScrollAnchor(.trailing, for: .initialOffset)
            .defaultScrollAnchor(.trailing, for: .sizeChanges)
            .frame(maxWidth: .infinity)
            trailing
        }
        .padding(.leading, SearchFieldStyle.leading)
        .padding(.trailing, showsMic ? SearchFieldStyle.micTrailing : SearchFieldStyle.clearTrailing)
        .frame(minHeight: SearchFieldStyle.height)
        .contentShape(.capsule)
        .onTapGesture { focused = true }
        .background { PublicMorphSurface(.searchGlass(focused: focused)) }
        .glassEffect(.regular, in: .capsule)
        .glassEffectID("field", in: glass)
    }

    @ViewBuilder private var trailing: some View {
        if showsMic {
            Button { edit(.dictate) } label: {
                Image(systemName: micSymbol)
                    .resizable()
                    .scaledToFit()
                    .frame(width: SearchFieldStyle.mic.width, height: SearchFieldStyle.mic.height)
                    .foregroundStyle(dictation.phase == .listening ? PublicColor.liveGreen : PublicColor.detail)
                    .padding(SearchFieldStyle.tapOutset)
                    .contentShape(.rect)
                    .padding(-SearchFieldStyle.tapOutset)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(dictation.isListening ? "Stop dictation" : "Dictate")
        } else {
            Button { edit(.clear) } label: {
                Image(systemName: "xmark.circle.fill")
                    .resizable()
                    .scaledToFit()
                    .frame(width: SearchFieldStyle.glyph, height: SearchFieldStyle.glyph)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(PublicColor.clearGlyph, PublicColor.muted)
                    .padding(SearchFieldStyle.tapOutset)
                    .contentShape(.rect)
                    .padding(-SearchFieldStyle.tapOutset)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Clear search")
        }
    }

    private var micSymbol: String {
        switch dictation.phase {
        case .denied, .unavailable: "mic.slash.fill"
        default: "mic.fill"
        }
    }

    private var close: some View {
        Button { edit(.end) } label: {
            SearchCloseGlyph()
                .stroke(PublicColor.text, style: StrokeStyle(lineWidth: SearchFieldStyle.closeStroke, lineCap: .round))
                .frame(width: SearchFieldStyle.closeGlyph, height: SearchFieldStyle.closeGlyph)
                .frame(width: SearchFieldStyle.height, height: SearchFieldStyle.height)
                .background { PublicMorphSurface(.searchGlass(focused: true, bottomRim: false)) }
                .contentShape(.circle)
                .glassEffect(.regular, in: .circle)
                .glassEffectID("close", in: glass)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close search")
    }

    /// Idle, the fade runs down past the home indicator. Editing, it ends at the keyboard and ground fills behind it,
    /// because the system keyboard is translucent and the results would show through it.
    @ViewBuilder private var veil: some View {
        if focused {
            VStack(spacing: 0) {
                fade.frame(height: height)
                PublicColor.ground
            }
            .ignoresSafeArea(.all, edges: .bottom)
        } else {
            fade.ignoresSafeArea(.container, edges: .bottom)
        }
    }

    private var fade: LinearGradient {
        let ground = PublicColor.ground
        let stops: [Gradient.Stop] = focused
            ? [.init(color: ground.opacity(0), location: 0), .init(color: ground.opacity(PublicInkLevel.searchVeil), location: 1)]
            : [.init(color: ground.opacity(0), location: 0), .init(color: ground.opacity(PublicInkLevel.drawerDot), location: 0.45),
               .init(color: ground, location: 1)]
        return LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
    }
}

/// A token in the field: its art, then its title. Backspace selects it before deleting it.
private struct SearchFieldToken: View {
    let title: String
    let icon: SearchTokenIcon
    let isSelected: Bool
    let select: () -> Void
    let remove: () -> Void

    var body: some View {
        HStack(spacing: isRank ? SearchFieldStyle.rankGap : SearchFieldStyle.tokenIconGap) {
            if case let .rank(rank) = icon {
                SearchFieldRankStamp(rank: rank)
            } else {
                SearchTokenIconView(icon: icon, size: SearchStyle.chipIcon)
            }
            Text(title).publicText(SearchStyle.chip).lineLimit(1)
        }
        .padding(.leading, icon == .none ? SearchFieldStyle.tokenTrailing : SearchFieldStyle.tokenLeading)
        .padding(.trailing, SearchFieldStyle.tokenTrailing)
        .frame(minHeight: SearchFieldStyle.tokenHeight)
        .background(isSelected ? PublicColor.machined : PublicColor.bezel, in: .capsule)
        .overlay {
            Capsule().strokeBorder(PublicColor.hairline)
        }
        .fixedSize()
        .contentShape(.capsule)
        .onTapGesture(perform: select)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) filter")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, select)
        .accessibilityAction(named: "Remove filter", remove)
    }

    private var isRank: Bool {
        if case .rank = icon { true } else { false }
    }
}

/// A rank token's stamp, at the field's 18 pt rather than the 20 pt chip a tile carries.
private struct SearchFieldRankStamp: View {
    let rank: Rarity

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SearchFieldStyle.rankRadius)
        let ink = SearchRankStamp.ink(rank)
        Text(rank.rawValue)
            .publicText(SearchFieldStyle.rankLetter, color: ink)
            .frame(width: SearchFieldStyle.rankStamp, height: SearchFieldStyle.rankStamp)
            .overlay { shape.strokeBorder(ink, lineWidth: SearchFieldStyle.rankRing) }
    }
}

/// The close circle's cross, drawn on the 16 pt box it is specified in.
nonisolated private struct SearchCloseGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let unit = min(rect.width, rect.height) / 16
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * unit, y: rect.minY + y * unit) }
        var path = Path()
        path.move(to: point(2.5, 2.5))
        path.addLine(to: point(13.5, 13.5))
        path.move(to: point(13.5, 2.5))
        path.addLine(to: point(2.5, 13.5))
        return path
    }
}

#if os(iOS)
/// The field's text, in UIKit so backspace on empty text reaches the tokens.
private struct SearchTextInput: UIViewRepresentable {
    @Binding var text: String
    @Binding var focused: Bool
    let label: String
    let prompt: String
    let backspace: () -> Bool
    let submit: () -> Void

    private static let caret: CGFloat = 4

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> BackspaceTextField {
        let field = BackspaceTextField()
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        field.font = UIFont.preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.textColor = UIColor(PublicColor.text)
        field.tintColor = UIColor(PublicColor.text)
        field.returnKeyType = .search
        field.autocorrectionType = .no
        field.autocapitalizationType = .none
        field.spellCheckingType = .no
        field.enablesReturnKeyAutomatically = false
        field.accessibilityTraits.insert(.searchField)
        return field
    }

    func updateUIView(_ field: BackspaceTextField, context: Context) {
        let coordinator = context.coordinator
        coordinator.input = self
        field.backspace = { coordinator.input.backspace() }
        if field.text != text { field.text = text }
        field.accessibilityLabel = label
        if field.attributedPlaceholder?.string ?? "" != prompt {
            field.attributedPlaceholder = NSAttributedString(string: prompt,
                                                             attributes: [.foregroundColor: UIColor(PublicColor.muted)])
        }
        if focused != field.isFirstResponder {
            let focused = focused
            Task { @MainActor in
                if focused { field.becomeFirstResponder() } else { field.resignFirstResponder() }
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView field: BackspaceTextField, context: Context) -> CGSize? {
        let font = field.font ?? UIFont.preferredFont(forTextStyle: .body)
        let shown = text.isEmpty ? prompt : text
        let width = (shown as NSString).size(withAttributes: [.font: font]).width
        return CGSize(width: ceil(width) + Self.caret, height: ceil(font.lineHeight))
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var input: SearchTextInput

        init(_ input: SearchTextInput) {
            self.input = input
        }

        @objc func changed(_ field: UITextField) {
            input.text = field.text ?? ""
        }

        func textFieldDidBeginEditing(_ field: UITextField) {
            if !input.focused { input.focused = true }
        }

        func textFieldDidEndEditing(_ field: UITextField) {
            if input.focused { input.focused = false }
        }

        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            input.submit()
            return false
        }
    }
}

final class BackspaceTextField: UITextField {
    /// Whether the tokens took the backspace; when they did not, the text loses a character.
    var backspace: () -> Bool = { false }

    override func deleteBackward() {
        if !backspace() { super.deleteBackward() }
    }
}
#else
private struct SearchTextInput: View {
    @Binding var text: String
    @Binding var focused: Bool
    let label: String
    let prompt: String
    let backspace: () -> Bool
    let submit: () -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(label, text: $text, prompt: Text(prompt))
            .textFieldStyle(.plain)
            .publicText(SearchFieldStyle.text)
            .focused($isFocused)
            .onSubmit(submit)
            .onChange(of: focused) { _, focused in isFocused = focused }
            .onChange(of: isFocused) { _, isFocused in focused = isFocused }
            .fixedSize()
    }
}
#endif
