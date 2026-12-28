#!/usr/bin/env python3
"""Require shared design tokens and enforce codebase laws on Swift sources."""
import plistlib
import re
import sys
from datetime import date, datetime, timezone
from pathlib import Path
from xml.parsers.expat import ExpatError

root = Path(__file__).resolve().parent.parent
scan_roots = ("Apps", "Extensions", "Packages")
rules = [
    (r'Color\((red|white|hue|\.sRGB|hex)\b|UIColor\((red|white|hue)', 'literal color: use PublicColor'),
    (r'\bColor\.(white|black|gray|blue|red|green|teal|orange|yellow|purple|pink|cyan|mint|indigo|brown)\b',
     'system color: use PublicColor'),
    (r'\.(foregroundStyle|foregroundColor|tint|fill|background)\(\.(white|black|gray|blue|red|green|teal|orange)\b',
     'system color: use PublicColor'),
    (r'\.font\(\.(system|largeTitle|title|title2|title3|headline|subheadline|body|callout|footnote|caption|caption2)\b'
     r'|Font\.(system|custom)\(|\.font\(\.custom', 'system font: use StationTypography'),
    (r'RoundedRectangle\(cornerRadius: *[0-9]|\.cornerRadius\(', 'literal radius: use PublicRadius'),
]

core_sources = 'Packages/StationCore/Sources/'
ui_sources = 'Packages/StationPublicUI/Sources/'
widget_sources = 'Packages/StationPublicWidgets/Sources/'
public_ui = ui_sources + 'StationPublicUI/'
public_widgets = widget_sources + 'StationPublicWidgets/'
station_design = 'Packages/StationDesignKit/Sources/StationDesignKit/'
# StationDesignKit doesn't build for watchOS, so the Watch defines its own tokens in one file.
watch_tokens = 'Apps/RiduStationWatch/Shared/WatchTokens.swift'
broadcast_deck = public_ui + 'Today/TodayBroadcastDeck.swift'
chromatic_heading = re.compile(r'\b(?:ChromaticName|titleGlitchCyan|titleGlitchMagenta|EndgameChromaticStamp)\b')
display_heading = re.compile(r'\b(?:StationDisplayHeading|Tektur\s*\.\s*font)\s*\(')
display_heading_sites = {
    station_design + 'StationDisplayHeading.swift',
    broadcast_deck,
    public_ui + 'Agents/AgentsOnDeckSlab.swift',
    public_ui + 'Codex/CodexBangbooSheet.swift',
    public_ui + 'Agents/BangbooSheet.swift',
    public_ui + 'Agents/BuildAgentPager.swift',
    public_ui + 'Agents/ShareSheet.swift',
    public_ui + 'Codex/BossDossierSheet.swift',
    public_ui + 'Codex/CodexAgentKitSheet.swift',
    public_ui + 'Share/ShareCardHeading.swift',
}
mock_glass = "mock glass action: use native interactive Liquid Glass"
ui_regression_rules = {
    (station_design, public_ui): (
        (chromatic_heading, "retired chromatic heading: use SF Pro or StationDisplayHeading on CRT posters"),
        (re.compile(r'\b(?:heroActionPill|StationHeroActionDivider)\b'), mock_glass),
    ),
    (public_ui + 'Events/EventDetailSheet.swift', public_ui + 'Endgame/EndgameAfterglowSheet.swift',
     public_ui + 'Codex/CodexScreen.swift'): (
        (re.compile(r'\.\s*publicSurface\s*\(\s*\.(?:drawerPill|glass)\s*\('), mock_glass),
    ),
    (public_ui + 'Kit/Search/SearchField.swift', public_ui + 'Kit/Deck/ViewSortMenu.swift'): (
        (re.compile(r'\b(?:background\s*\(\s*\.\w+Material\b|glassEffect\s*\(\s*\.(?:clear|regular)\b)'),
         "search controls must use Station glass without a material backing or separate tint"),
    ),
    (public_ui + 'Shell/SidebarPanel.swift',): (
        (re.compile(r'\.\s*background\s*\(\s*PublicColor\.bezel\s*,\s*in:\s*Circle\('), mock_glass),
    ),
    (public_ui + 'Shell/StationShell.swift',): (
        (re.compile(r'\bcloseAndPerform\s*\{\s*onOpenAccount\('),
         "sidebar Account: present directly from the Account button"),
    ),
}
pulls_segmented = re.compile(r'\.\s*pickerStyle\s*\(\s*\.segmented\b')
glass_effect = re.compile(r'\bglassEffect\s*\(')
painted_surface = re.compile(r'\bPublic(?:Morph)?Surface\b|\.\s*publicSurface\s*\(')
painted_glass = "Liquid Glass gets no painted wash; delete the PublicSurface background"
surface_overlay = re.compile(r'\.\s*overlay\s*\{\s*(?:if\s+\w+\s*\{\s*)?PublicSurface\s*\(')
public_color_definitions = {
    station_design + 'PublicTokens.swift': r'(init|.*\bstatic let )',
    public_ui + 'Kit/PolychromeGlyph.swift': r'private static let ',
    public_ui + 'Agents/AgentsStyle.swift': r'static let |case |default:|Color\(hue:',
    public_ui + 'Agents/BuildSheet.swift': r'static let ',
    public_ui + 'Endgame/EndgameStyle.swift': r'static let |\.init\(color:',
    public_ui + 'Events/EventsStyle.swift': r'static let ',
    public_ui + 'Pulls/PullsStyle.swift': r'static let ',
    public_widgets + 'Views/WidgetParts.swift': r'Color\(\.sRGB, red: Double\(hex',
    public_ui + 'Account/AccountSignInSheet.swift': r'Color\.white\.ignoresSafeArea\(edges: \.bottom\)$',
    public_ui + 'Account/PublicWebView.swift': r'Color\.white$',
    watch_tokens: r'static let ',
}
public_type_definition = station_design + 'StationTypography.swift'
public_motion_definition = station_design + 'PublicMotion.swift'

promotion_plist_key = "CADisableMinimumFrameDurationOnPhone"
snapshot_roots = ("Apps/", "Packages/StationDesignKit/", "Packages/StationPublicUI/")
ui_roots = (*snapshot_roots, "Extensions/", "Packages/StationPublicWidgets/")
formatter_init = r'\b(?:Date|Number|ISO8601Date|RelativeDateTime|ByteCount)Formatter\s*\(\s*\)'
promotion_rules = {
    "no-sync-snapshot-blur": re.compile(r'\b(?:drawHierarchy|CIContext)\s*\('),
    "no-view-layer-shadow": re.compile(r'\.\s*shadow\s*\(\s*(?:color\s*:|\.\s*drop\s*\()'),
    "no-live-blur-or-mask": re.compile(r'\.\s*(?:blur\s*\(|mask\s*[({])'),
    "no-inline-formatter": re.compile(formatter_init),
    "no-mainactor-image-decode": re.compile(r'\b(?:UIImage\s*\(\s*data\s*:|AsyncImage\s*\()'),
    "no-path-subtracting": re.compile(r'\.\s*subtracting\s*\('),
}
promotion_ceilings = {
    "no-inline-formatter": {},
    "no-live-blur-or-mask": {
        # Veil and drum blurs, the drawer window's foot fade, and the stretch slab's fixed-height bevel fade.
        station_design + "PublicHead.swift": 4,
        # Only the narrow material strip under a pinned deck heading, never the scrolling cards.
        public_ui + "Kit/Deck/DeckRow.swift": 1,
        # Boss art fades into the stage without covering the monogram below it.
        public_ui + "Endgame/EndgameParts.swift": 2,
        public_ui + "Events/EventsCodes.swift": 1,
        public_ui + "Events/EventsStyle.swift": 1,
        # Today deck parts soften only while hidden or leaving; at rest the radius is 0 and nothing is blurred.
        public_ui + "Today/TodayMotion.swift": 1,
        # The claimed ticket's zoom from nowhere carries motion blur for its first 200 ms, once a day.
        public_ui + "Today/TodayClaimCeremony.swift": 1,
    },
    "no-today-swiftui-menu": {
        # The Actions menu sits in the toolbar, outside the scrolling page.
        public_ui + "Today/TodayScreen.swift": 1,
    },
    "no-view-layer-shadow": {
        # These shadows follow the transparent artwork's silhouette.
        public_ui + "Endgame/EndgameParts.swift": 1,
    },
}
swift_noncode = re.compile(
    r'//[^\n]*|(?P<block>/\*)|(?P<hashes>#+)(?P<quote>"""|").*?(?P=quote)(?P=hashes)'
    r'|"""(?:\\.|(?!""").)*"""|"(?:\\.|[^"\\\n])*"',
    re.DOTALL,
)
block_comment_delimiters = re.compile(r'/\*|\*/')
scroll_view = re.compile(r"\bScrollView\b\s*")
scroll_indicators = re.compile(r"\.\s*scrollIndicators\b")
hidden_indicators = re.compile(r"\s*\.\s*scrollIndicators\s*\(\s*\.\s*hidden\s*\)")
whitespace = re.compile(r"\s*")
public_head_call = re.compile(r"\bPublicHead\s*\(")
brush_wordmark_call = re.compile(r"\bBrushWordmark\s*\(")
canvas_filter = re.compile(r'\.\s*addFilter\s*\(\s*\.\s*(?:shadow|blur)\s*\(')
filtered_receiver = re.compile(r'(?P<receiver>\b\w+)' + canvas_filter.pattern)
swiftui_menu = re.compile(r'\bMenu\s*(?=\(|\{)')
ios_condition = re.compile(r'^\s*os\s*\(\s*iOS\s*\)\s*$')
canvas_block = re.compile(r'\bCanvas\s*(?=\(|\{)')
swift_loop = re.compile(r'\b(?:for\s+(?:case\s+)?[\w(][^{};]*?\bin\b|while\s+(?!\{))[^{};]*\{')
canvas_draw = re.compile(r'\b(?P<receiver>\w+)\s*\.\s*(?:fill|stroke|draw|drawLayer)\s*(?=\(|\{)')
surface_init = re.compile(r'\bPublicSurface\s*(?:\.\s*init\s*)?\(')
surface_style = re.compile(r'\b(?:paints|shadows)\s*:\s*')
local_binding = re.compile(r'\b(?:let|var)\s+(?P<name>\w+)(?:\s*:[^=;{}\n]+)?\s*=\s*(?!=)')
swift_word = re.compile(r'\b[A-Za-z_]\w*\b')
frame_input = re.compile(r'^(?:roll|pitch|tilt|motion|timeline|phase|displayLink|timestamp)$'
                         r'|^(?:roll|pitch|tilt|motion|timeline|phase)[A-Z]|(?:Roll|Pitch|Tilt|Motion|Timeline|Phase)$')
timeline_view = re.compile(r'\bTimelineView\s*\(')
timeline_parameter = re.compile(r'\s*\{\s*(?P<name>\w+)\s+in\b')
expression_delimiter = re.compile(r'[()\[\]{},;\n]')
drawing_symbols = re.compile(r'\b(?:Canvas|GraphicsContext|Path|CGPath|CGMutablePath)\b')
drawing_filename = re.compile(r'Draw(?!er)|Canvas')
static_initializer = re.compile(r'\bstatic\s+(?:let|var)\s+\w+\s*(?::[^=;{}\n]+)?=\s*')
cached_formatter_init = re.compile(r'(?:Foundation\s*\.\s*)?(' + formatter_init + ')')
braces = re.compile(r'[{}]')
parentheses = re.compile(r'[()]')
invoke_closure = re.compile(r'\s*\(\s*\)')
shadow_only_option = re.compile(r'\boptions\s*:\s*(?:\[[^\]]*?)?\.\s*shadowOnly\b')

drawer_api = {
    station_design + 'StationDrawer.swift',
    station_design + 'StationModal.swift',
}
modal_files = {
    public_ui + 'Account/AccountSignInSheet.swift',
    public_ui + 'Pulls/PullsEditSheets.swift',
}
builds_drawer = re.compile(r'\bStationDrawer\(|\bStationModal\(')
retired_sheet = re.compile(r'\b(PublicSheet|CompanionSheet|OfflineNavStatusWindow)\b')
raw_presentation = re.compile(r'\.presentation(Detents|Background|DragIndicator|CornerRadius)\s*[({]')
drawer_close = re.compile(r'Button\(role:\s*\.close\)|placement:\s*\.cancellationAction|Image\(systemName:\s*"xmark"\)')
drawer_title_bar = re.compile(r'\.navigationTitle\(|TitleDisplayMode\(|\.toolbar\(removing:\s*\.title\)|\.navigationSubtitle\(')
drawer_nav_stack = re.compile(r'\bNavigationStack\s*\{')
drawer_opaque_box = re.compile(r'\.(background|fill)\(PublicColor\.')

top_drawer_button = re.compile(r'\bButton\s*(?:<[^<>{}\n]+>\s*)?(?:\.\s*init\s*)?(?=[({])')
top_drawer_nav_comment = re.compile(r'// style: allow-top-drawer-nav:\s*\S.*')
top_drawer_navigation = {
    # PullsScreen opens the selected overview destination.
    public_ui + 'Pulls/PullsInstrument.swift': re.compile(
        r'Button\s*\{\s*open\s*\(\s*row\s*\.\s*destination\s*\)\s*\}\s*label\s*:'
    ),
}

# Feature entry points with their own UI integration. Core scoring and simulation helpers are composed into features.
core_feature_name = r'\w*Client|DiscGradingEngine|EndgameTeamAllocator|GachaProbabilityEngine|RosterPullAdvisor'
core_feature_declaration = re.compile(
    r'\bpublic\s+(?:(?:final|indirect|nonisolated)\s+)*(?:struct|class|actor|enum)\s+'
    rf'(?P<name>{core_feature_name})\b'
)
core_feature_reference = re.compile(rf'\b(?:{core_feature_name})\b')
unwired_waiver = re.compile(r'// style: allow-unwired\(GAR-[0-9]+, expires: (?P<expires>[0-9]{4}-[0-9]{2}-[0-9]{2})\)')
scoped_style_comments = ('// style: allow-top-drawer-nav:', '// style: allow-unwired(')

curve = re.compile(r'(?:(?<![\w)\]])|\bAnimation)\.(smooth|easeOut|easeInOut|spring|bouncy|snappy)\(')
stroke = re.compile(r'strokeBorder\(|\.stroke\(|\.border\(')
selection_state = re.compile(r'\b(is)?(selected|selection|picked|isOn|on|focused|focus|next|outlined|chosen|counted|current|active)\b',
                             re.IGNORECASE)
opening_if = re.compile(r'^\s*(\}\s*else\s+)?if\b')

paper_url = re.compile(r'app\.paper\.design', re.IGNORECASE)
stale_brand = re.compile(r'\bZZZ\s+Station\b', re.IGNORECASE)
paper_doc_comment = re.compile(r'///\s*Paper\b|///.*\bPaper\s+`')
unique_keys_dict = re.compile(r'\bDictionary\s*\(\s*uniqueKeysWithValues\s*:')
unique_keys_justification = re.compile(r'//\s*(?:style:\s*allow\s*[:\-—]|unique-keys\s*:)\s*\S')
cond_directive = re.compile(r'^\s*#(if|elseif|else|endif)\b(.*)$')
testflight_condition = re.compile(r'\bTESTFLIGHT\b')
testflight_gate_error = "TESTFLIGHT is reserved for Ceremony Lab and requires #if DEBUG || TESTFLIGHT"
ceremony_lab_files = {public_ui + path for path in (
    "Welcome/FirstSignalView.swift",
    "Endgame/EndgameAfterglowSheet.swift",
    "Events/EventsCodesSheet.swift",
    "Lab/CeremonyLab.swift",
    "Lab/CeremonyLabKeys.swift",
    "Lab/CeremonyLabAccount.swift",
    "Lab/CeremonyLabPreviews.swift",
    "Lab/CeremonyLabTickets.swift",
    "Lab/VisorBootChoreography.swift",
    "Lab/VisorHatchLab.swift",
    "Lab/VisorHatchRenderer.swift",
    "Lab/VisorHatchScript.swift",
    "Lab/VisorStage.swift",
    # The Lab's icon previews answer from a script instead of StoreKit.
    "Settings/StationIconStore.swift",
    "Shell/PublicNavigation.swift",
    "Shell/PublicRoot.swift",
    "Shell/SidebarSettingsSheet.swift",
    # The launch hands its real stages to the Visor Hatch, and logs them for -visorPerfLog.
    "Station/PublicLaunchTimeline.swift",
    "Station/PublicStation.swift",
    "Today/TodayBroadcastDeck.swift",
    "Today/TodayClaimStage.swift",
    "Today/TodayEngagementRow.swift",
    "Today/TodayPass.swift",
    "Today/TodayPassWell.swift",
    "Today/TodayScreen.swift",
)} | {
    # The Visor Hatch plays over the real cold launch in TestFlight builds.
    'Apps/RiduStation/Sources/RiduStationApp.swift',
}

package_source_prefixes = (
    core_sources,
    'Packages/StationDesignKit/Sources/',
    ui_sources,
    widget_sources,
)
dict_guarded_prefixes = (core_sources, ui_sources)


def code(line):
    """The line without its trailing `//` comment."""
    return line.split('//', 1)[0]


def requires_flag(condition, flag):
    """Recognize a required flag in a Swift #if / #elseif conjunction."""
    expr = code(condition).strip()
    if '||' in expr or re.search(r'!\s*\(', expr):
        return False
    terms = [term.strip().strip('()') for term in expr.split('&&')]
    return flag in terms


def is_debug_only(condition):
    return requires_flag(condition, 'DEBUG')


def is_ceremony_lab_gate(filename, condition):
    return filename in ceremony_lab_files and re.fullmatch(r'\s*DEBUG\s*\|\|\s*TESTFLIGHT\s*', condition) is not None


def tied_to_selection(lines, index):
    """Whether the stroke on `lines[index]` is drawn for a selection: its own line reads a selection state, or an `if`
    on one of the two lines above (that opens the block it sits in) does."""
    if selection_state.search(code(lines[index])):
        return True
    return any(opening_if.match(lines[above]) and selection_state.search(code(lines[above]))
               for above in range(max(0, index - 2), index))


def blank_noncode(text):
    return re.sub(r'[^\n]', ' ', text)


def closing_delimiter(source, start, delimiters):
    opening = delimiters.match(source, start)[0]
    depth = 0
    for delimiter in delimiters.finditer(source, start):
        depth += 1 if delimiter[0] == opening else -1
        if depth == 0:
            return delimiter
    return None


def scan_swift(text, *, keep_strings=False):
    chunks = []
    style_comments = {}
    start = 0
    while match := swift_noncode.search(text, start):
        end = match.end()
        if match["block"]:
            close = closing_delimiter(text, match.start(), block_comment_delimiters)
            end = close.end() if close else len(text)
        elif match[0].startswith(scoped_style_comments):
            line = text.count("\n", 0, match.start()) + 1
            style_comments[line] = match[0]
        chunks.append(text[start:match.start()])
        token = text[match.start():end]
        chunks.append(token if keep_strings and not token.startswith('/') else blank_noncode(token))
        start = end
    chunks.append(text[start:])
    return "".join(chunks), style_comments


def preceding_style_comment(lines, style_comments, line):
    comment = style_comments.get(line - 1, "")
    return comment.rstrip() if comment and lines[line - 2].lstrip() == comment else ""


def top_drawer_problems(filename, source, lines, style_comments):
    approved = top_drawer_navigation.get(filename)
    for match in top_drawer_button.finditer(source):
        if approved and approved.match(source, match.start()):
            approved = None
            continue
        line = source.count("\n", 0, match.start()) + 1
        if top_drawer_nav_comment.fullmatch(style_comments.get(line, "")) or top_drawer_nav_comment.fullmatch(
            preceding_style_comment(lines, style_comments, line)
        ):
            continue
        yield (
            f"{filename}:{line}: top-drawer-overview-only: move the action to the page or a sheet. "
            "Use a TopDrawerJump or NavigationLink for navigation, or add '// style: allow-top-drawer-nav: <reason>' "
            "on or directly above a navigation Button."
        )


def unwired_client_problems(declarations, references):
    today = datetime.now(timezone.utc).date()
    for filename, line, name, comment in declarations:
        if name in references:
            continue
        waiver = unwired_waiver.fullmatch(comment)
        reason = ""
        if waiver:
            try:
                if date.fromisoformat(waiver["expires"]) > today:
                    continue
                reason = f"The waiver expired on {waiver['expires']}. "
            except ValueError:
                reason = "The waiver date is invalid. "
        yield (
            f"{filename}:{line}: anti-void-unwired-client: {name} has no reference in "
            f"StationPublicUI or StationPublicWidgets. {reason}Wire it there or add "
            "'// style: allow-unwired(GAR-XX, expires: YYYY-MM-DD)' directly above the declaration."
        )


def scroll_indicator_problems(filename, source):
    for match in scroll_view.finditer(source):
        end = match.end()
        if source[end:end + 1] == "(":
            close = closing_delimiter(source, end, parentheses)
            if close:
                end = whitespace.match(source, close.end()).end()
        if source[end:end + 1] == "{":
            close = closing_delimiter(source, end, braces)
            if close:
                end = close.end()
        if end == match.end() or not hidden_indicators.match(source, end):
            line = source.count("\n", 0, match.start()) + 1
            yield f"{filename}:{line}: hidden-scroll-indicators: add .scrollIndicators(.hidden) directly to ScrollView"
    for match in scroll_indicators.finditer(source):
        if not hidden_indicators.match(source, match.start()):
            line = source.count("\n", 0, match.start()) + 1
            yield f"{filename}:{line}: hidden-scroll-indicators: hide indicators on both axes"


def public_head_wordmark_problems(filename, source):
    """Each `PublicHead(...) { wordmark } medium: { ... }` must draw its wordmark slot with `BrushWordmark(`."""
    for match in public_head_call.finditer(source):
        close = closing_delimiter(source, match.end() - 1, parentheses)
        slot = ""
        if close:
            start = whitespace.match(source, close.end()).end()
            if source[start:start + 1] == "{":
                end = closing_delimiter(source, start, braces)
                slot = source[start:end.end()] if end else ""
        if not brush_wordmark_call.search(slot):
            line = source.count("\n", 0, match.start()) + 1
            yield (
                f"{filename}:{line}: public-head-brush-wordmark: draw the PublicHead wordmark slot "
                "with BrushWordmark(...), not Text or another view"
            )


def formatter_cache_ranges(source):
    for initializer in static_initializer.finditer(source):
        start = initializer.end()
        direct = cached_formatter_init.match(source, start)
        if direct:
            yield direct.span(1)
        elif source[start:start + 1] == "{":
            close = closing_delimiter(source, start, braces)
            if close and invoke_closure.match(source, close.end()):
                yield start, close.end()


def is_shadow_only_filter(source, match):
    start = source.index("(", match.start(), match.end())
    close = closing_delimiter(source, start, parentheses)
    return close and shadow_only_option.search(source, start, close.start())


def filtered_canvas_loop_lines(source):
    for canvas in canvas_block.finditer(source):
        opening = canvas.end()
        if source[opening] == '(':
            arguments = closing_delimiter(source, opening, parentheses)
            if not arguments:
                continue
            opening = whitespace.match(source, arguments.end()).end()
        if source[opening:opening + 1] != '{':
            continue
        end = closing_delimiter(source, opening, braces)
        if not end:
            continue
        loops = []
        for loop in swift_loop.finditer(source, opening + 1, end.start()):
            close = closing_delimiter(source, loop.end() - 1, braces)
            if close:
                loops.append((loop.end(), close.start()))
        filters = list(filtered_receiver.finditer(source, opening + 1, end.start()))
        for draw in canvas_draw.finditer(source, opening + 1, end.start()):
            if any(start <= draw.start() < stop for start, stop in loops) and any(
                f.start() < draw.start() and f['receiver'] == draw['receiver'] for f in filters
            ):
                yield source.count('\n', 0, draw.start()) + 1


def expression_end(source, start, limit):
    groups = {'(': parentheses, '[': re.compile(r'[\[\]]'), '{': braces}
    while delimiter := expression_delimiter.search(source, start, limit):
        token = delimiter[0]
        if token in groups:
            close = closing_delimiter(source, delimiter.start(), groups[token])
            if not close:
                break
            start = close.end()
        elif token == '\n' and source[whitespace.match(source, delimiter.end()).end():].startswith(('.', '?')):
            start = delimiter.end()
        else:
            return delimiter.start()
    return limit


def motion_surface_lines(source):
    calls = list(surface_init.finditer(source))
    if not calls:
        return
    timelines = []
    for timeline in timeline_view.finditer(source):
        arguments = closing_delimiter(source, timeline.end() - 1, parentheses)
        parameter = arguments and timeline_parameter.match(source, arguments.end())
        if parameter:
            opening = source.index('{', parameter.start(), parameter.end())
            close = closing_delimiter(source, opening, braces)
            if close:
                timelines.append((parameter['name'], parameter.end(), close.start()))
    bindings = {}
    stack = []
    tokens = sorted([*braces.finditer(source), *local_binding.finditer(source)], key=lambda token: token.start())
    for token in tokens:
        if token[0] == '{':
            stack.append([])
        elif token[0] == '}':
            if stack:
                for binding in stack.pop():
                    binding[2] = token.start()
        else:
            binding = [token.start(), token.end(), len(source)]
            bindings.setdefault(token['name'], []).append(binding)
            if stack:
                stack[-1].append(binding)

    def reads_motion(start, end, before):
        for word in swift_word.finditer(source, start, end):
            name = word[0]
            if name != 'reduceMotion' and frame_input.search(name):
                return True
            if any(name == parameter and first <= word.start() < last for parameter, first, last in timelines):
                return True
            for declaration, value, scope_end in reversed(bindings.get(name, ())):
                if declaration < before < scope_end:
                    if reads_motion(value, expression_end(source, value, scope_end), declaration):
                        return True
                    break
        return False

    for call in calls:
        close = closing_delimiter(source, call.end() - 1, parentheses)
        if close and any(reads_motion(arg.end(), expression_end(source, arg.end(), close.start()), call.start())
                         for arg in surface_style.finditer(source, call.end(), close.start())):
            yield source.count('\n', 0, call.start()) + 1


def today_menu_lines(source):
    """SwiftUI `Menu` calls outside the non-iOS branch of an `#if os(iOS)`. On iOS a SwiftUI `Menu` in the scrolling
    Today page redraws the slab around it on every frame of a scroll, so the page hangs its menus off UIKit."""
    branches = []
    for number, line in enumerate(source.splitlines(), 1):
        directive = cond_directive.match(line)
        if directive:
            kind, rest = directive.group(1), directive.group(2)
            if kind == "if":
                branches.append([bool(ios_condition.match(rest)), False])
            elif kind in ("elseif", "else") and branches:
                branches[-1][1] = branches[-1][0]
            elif kind == "endif" and branches:
                branches.pop()
            continue
        if any(skip for _, skip in branches):
            continue
        yield from (number for _ in swiftui_menu.finditer(line))


def promotion_matches(filename, source):
    if not filename.startswith(ui_roots):
        return
    yield "no-filtered-canvas-loop", list(filtered_canvas_loop_lines(source))
    yield "no-motion-surface-style", list(motion_surface_lines(source))
    if filename.startswith(public_ui + "Today/"):
        yield "no-today-swiftui-menu", list(today_menu_lines(source))
    source = canvas_filter.sub(lambda match: blank_noncode(match[0]), source)
    cache_ranges = list(formatter_cache_ranges(source))
    for rule, pattern in promotion_rules.items():
        if rule == "no-sync-snapshot-blur" and not filename.startswith(snapshot_roots):
            continue
        if rule == "no-path-subtracting" and not (
            drawing_filename.search(Path(filename).stem) or drawing_symbols.search(source)
        ):
            continue
        lines = []
        for match in pattern.finditer(source):
            if rule == "no-view-layer-shadow" and is_shadow_only_filter(source, match):
                continue
            if rule == "no-inline-formatter" and any(
                start <= match.start() < end for start, end in cache_ranges
            ):
                continue
            lines.append(source.count("\n", 0, match.start()) + 1)
        yield rule, lines


def promotion_plist_problems(repo_root):
    for path in sorted(repo_root.glob("Apps/*/Info.plist")):
        filename = path.relative_to(repo_root).as_posix()
        try:
            plist = plistlib.loads(path.read_bytes())
        except (OSError, ValueError, ExpatError, plistlib.InvalidFileException) as error:
            yield f"{filename}: promotion-120hz-plist: could not read plist ({error})"
            continue
        if isinstance(plist, dict) and plist.get("WKApplication") is True:
            continue
        if not isinstance(plist, dict) or plist.get(promotion_plist_key) is not True:
            yield f"{filename}: promotion-120hz-plist: set {promotion_plist_key} to true"


def ui_regression_problems(filename, source):
    if filename.startswith(("Apps/", station_design, ui_sources)):
        allowed = 1 if filename in display_heading_sites else 0
        for match in list(display_heading.finditer(source))[allowed:]:
            line = source.count("\n", 0, match.start()) + 1
            yield (f"{filename}:{line}: strict-3-font-law: Tektur is reserved for CRT poster headings. "
                   "Use StationTypography for SF Pro or StationDrawerHeader in a drawer.")
    if filename.startswith(public_ui + "Pulls/"):
        for match in pulls_segmented.finditer(source):
            line = source.count("\n", 0, match.start()) + 1
            yield f"{filename}:{line}: stock segmented picker: use StationSegments"
    if "/Pulls/" in filename:
        return
    for prefixes, ruleset in ui_regression_rules.items():
        if filename.startswith(prefixes):
            for pattern, message in ruleset:
                for match in pattern.finditer(source):
                    line = source.count("\n", 0, match.start()) + 1
                    yield f"{filename}:{line}: {message}"
    if filename == broadcast_deck:
        for match in surface_overlay.finditer(source):
            close = closing_delimiter(source, match.end() - 1, parentheses)
            if close and re.search(r'\.\s*outer\s*\(', source[match.end():close.start()]):
                line = source.count("\n", 0, match.start()) + 1
                yield f"{filename}:{line}: thumbnail frame: draw PublicSurface behind the artwork"


def skip_space_back(source, index):
    while index >= 0 and source[index].isspace():
        index -= 1
    return index


def skip_space(source, index):
    while index < len(source) and source[index].isspace():
        index += 1
    return index


def opener_before(source, close):
    """The `(` or `{` that the `)` or `}` at `close` closes."""
    pair = {")": "(", "}": "{"}[source[close]]
    depth = 0
    for index in range(close, -1, -1):
        if source[index] == source[close]:
            depth += 1
        elif source[index] == pair:
            depth -= 1
            if depth == 0:
                return index
    return None


def modifier_chain(source, call_start, call_end):
    """The source of every modifier chained onto the same view as the call spanning `call_start:call_end`, the base
    view and its content left out."""
    segments = []
    end = call_start
    index = skip_space_back(source, call_start - 1)
    while True:
        while index >= 0 and source[index] in ")}":
            opener = opener_before(source, index)
            if opener is None:
                return segments
            index = skip_space_back(source, opener - 1)
        name_end = index
        while index >= 0 and (source[index].isalnum() or source[index] == "_"):
            index -= 1
        if index == name_end:
            break
        dot = skip_space_back(source, index)
        if dot < 0 or source[dot] != ".":
            break
        segments.append(source[dot:end])
        end = dot
        index = skip_space_back(source, dot - 1)
    index = call_end
    while (dot := skip_space(source, index)) < len(source) and source[dot] == ".":
        index = dot + 1
        while index < len(source) and (source[index].isalnum() or source[index] == "_"):
            index += 1
        while (opener := skip_space(source, index)) < len(source) and source[opener] in "({":
            close = closing_delimiter(source, opener, parentheses if source[opener] == "(" else braces)
            if close is None:
                break
            index = close.end()
        segments.append(source[dot:index])
    return segments


def painted_glass_problems(filename, source):
    for match in glass_effect.finditer(source):
        close = closing_delimiter(source, match.end() - 1, parentheses)
        start = match.start() - 1 if match.start() and source[match.start() - 1] == "." else match.start()
        if close and any(painted_surface.search(segment)
                         for segment in modifier_chain(source, start, close.end())):
            line = source.count("\n", 0, match.start()) + 1
            yield f"{filename}:{line}: {painted_glass}"


def check_repo(repo_root=root):
    problems = list(promotion_plist_problems(repo_root))
    notes = []
    core_declarations = []
    ui_references = set()
    for directory in scan_roots:
        scan_dir = repo_root / directory
        if not scan_dir.exists():
            continue
        for path in sorted(scan_dir.rglob("*.swift")):
            relative = path.relative_to(repo_root)
            parts = set(relative.parts)
            if parts & {".build", "Tests", "TestSupport"}:
                continue
            filename = relative.as_posix()
            text = path.read_text(encoding="utf-8")
            swift_code, style_comments = scan_swift(text)
            lines = text.splitlines()
            is_fixture = "Fixture" in path.name
            if filename.startswith(core_sources):
                for declaration in core_feature_declaration.finditer(swift_code):
                    line = swift_code.count("\n", 0, declaration.start()) + 1
                    comment = preceding_style_comment(lines, style_comments, line)
                    core_declarations.append((filename, line, declaration["name"], comment))
            elif filename.startswith((ui_sources, widget_sources)) and not (is_fixture or "Fixture" in parts):
                ui_references.update(core_feature_reference.findall(swift_code))
            if filename.startswith(ui_sources) and path.name.endswith("Instrument.swift"):
                problems.extend(top_drawer_problems(filename, swift_code, lines, style_comments))
            problems.extend(scroll_indicator_problems(filename, swift_code))
            if filename.startswith(public_ui) and "Lab" not in parts:
                problems.extend(public_head_wordmark_problems(filename, swift_code))
            problems.extend(ui_regression_problems(filename, swift_code))
            problems.extend(painted_glass_problems(filename, swift_code))
            for rule, match_lines in promotion_matches(filename, swift_code):
                ceiling = promotion_ceilings.get(rule, {}).get(filename, 0)
                count = len(match_lines)
                if count > ceiling:
                    problems.extend(
                        f"{filename}:{line}: {rule} ({count} > ceiling {ceiling})"
                        for line in match_lines[ceiling:]
                    )
                elif count < ceiling:
                    notes.append(f"{filename}: {rule} decreased from {ceiling} to {count}")
            is_package_source = filename.startswith(package_source_prefixes)
            is_dict_guarded = filename.startswith(dict_guarded_prefixes)
            is_drawer_file = filename not in drawer_api and (
                bool(builds_drawer.search(text))
                or path.name.endswith("Sheet.swift")
                or path.name == "AccountColdStart.swift"
            )
            debug_stack = []
            for index, (line, cleaned) in enumerate(zip(lines, swift_code.splitlines())):
                directive = cond_directive.match(cleaned)
                if directive:
                    kind, rest = directive.group(1), directive.group(2)
                    if testflight_condition.search(rest) and not is_ceremony_lab_gate(filename, rest):
                        problems.append(f"{filename}:{index + 1}: {testflight_gate_error}")
                    if kind == "if":
                        debug_stack.append(is_debug_only(rest))
                    elif kind == "elseif" and debug_stack:
                        debug_stack[-1] = is_debug_only(rest)
                    elif kind == "else" and debug_stack:
                        debug_stack[-1] = False
                    elif kind == "endif" and debug_stack:
                        debug_stack.pop()
                    continue

                in_debug = any(debug_stack)
                source = code(line)
                scoped_allow = index + 1 in style_comments

                if not in_debug and paper_url.search(line):
                    problems.append(f"{filename}:{index + 1}: Paper URL in non-DEBUG source: guard with #if DEBUG or remove")
                if is_package_source and stale_brand.search(line):
                    problems.append(f"{filename}:{index + 1}: stale brand 'ZZZ Station': use 'Ridu Station'")
                if filename.startswith("Packages/") and paper_doc_comment.search(line):
                    problems.append(f"{filename}:{index + 1}: internal Paper node-ID comment: remove design-tool reference")
                if is_dict_guarded and unique_keys_dict.search(source) and (
                    scoped_allow or not unique_keys_justification.search(line)
                ):
                    problems.append(
                        f"{filename}:{index + 1}: unguarded Dictionary(uniqueKeysWithValues:): "
                        "use uniquingKeysWith: or add '// style: allow: <reason>'"
                    )

                if retired_sheet.search(source):
                    problems.append(
                        f"{filename}:{index + 1}: retired sheet wrapper: use StationDrawer(.heroPeek | .fitted | .workspace), "
                        "or StationModal (allowlisted)"
                    )
                if filename not in drawer_api and raw_presentation.search(source):
                    problems.append(
                        f"{filename}:{index + 1}: raw presentation modifier: StationDrawer and StationModal own "
                        "detents, drag indicator, corner radius, and surface"
                    )
                if filename not in (drawer_api | modal_files) and drawer_close.search(source):
                    problems.append(
                        f"{filename}:{index + 1}: drawer close chrome: rely on the native grabber, drag, and tap-outside "
                        "dismiss (only allowlisted StationModal files may add close or cancel controls)"
                    )
                if is_drawer_file and filename not in modal_files and drawer_title_bar.search(source):
                    problems.append(
                        f"{filename}:{index + 1}: drawer title bar: regular drawers have no nav bar; "
                        "use the hero or scrolling StationDrawerHeader"
                    )
                if is_drawer_file and filename not in modal_files and drawer_nav_stack.search(source):
                    problems.append(
                        f"{filename}:{index + 1}: drawer in a NavigationStack: push in content or use an allowlisted StationModal"
                    )
                if is_drawer_file and drawer_opaque_box.search(source):
                    problems.append(
                        f"{filename}:{index + 1}: opaque PublicColor box in a drawer: use adaptive .publicSurface(...); "
                        "hardware objects belong in their own files"
                    )

                if is_fixture or ("// style: allow" in line and not scoped_allow):
                    continue
                for pattern, rule in rules:
                    if rule.endswith("PublicColor") and re.match(public_color_definitions.get(filename, r'(?!)'), source.strip()):
                        continue
                    if rule.startswith("system font") and filename in (public_type_definition, watch_tokens):
                        continue
                    if re.search(pattern, source):
                        problems.append(f"{filename}:{index + 1}: {rule}")
                curve_definition = (
                    filename in (public_motion_definition, watch_tokens) and "static let " in source
                    or filename == station_design + "PublicHeadSettle.swift" and re.search(r'(self = |case )\.spring\(', source)
                )
                if curve.search(source) and not curve_definition:
                    problems.append(f"{filename}:{index + 1}: inline animation curve: use PublicMotion")
                if stroke.search(source) and tied_to_selection(lines, index):
                    problems.append(f"{filename}:{index + 1}: show selection with a fill")
    problems.extend(unwired_client_problems(core_declarations, ui_references))
    return problems, notes


def main(argv=None):
    args = list(sys.argv[1:] if argv is None else argv)
    target = root
    if len(args) == 2 and args[0] == "--root":
        target = Path(args[1]).resolve()
    elif args:
        sys.exit("usage: check-style.py [--root <path>]")
    problems, notes = check_repo(target)
    for note in notes:
        print(note)
    if problems:
        sys.exit("\n".join(problems))
    print("Style check passed.")


if __name__ == "__main__":
    main()
