#!/usr/bin/env python3
"""Require shared color, typography, radius, and motion tokens on SwiftUI screens."""
import re
import sys
from pathlib import Path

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

public_ui = 'Packages/StationPublicUI/Sources/StationPublicUI/'
public_widgets = 'Packages/StationPublicWidgets/Sources/StationPublicWidgets/'
station_design = 'Packages/StationDesignKit/Sources/StationDesignKit/'
public_color_definitions = {
    station_design + 'PublicTokens.swift': r'(init|.*\bstatic let )',
    public_ui + 'Kit/PolychromeGlyph.swift': r'private static let ',
    public_ui + 'Agents/AgentsStyle.swift': r'static let |case |default:|Color\(hue:',
    public_ui + 'Agents/BuildSheet.swift': r'static let ',
    public_ui + 'Agents/ShareSheet.swift': r'static let group = ',
    public_ui + 'Endgame/EndgameParts.swift': r'case \.(physical|fire|ice|electric|ether|wind):',
    public_ui + 'Endgame/EndgameStyle.swift': r'static let |\.init\(color:',
    public_ui + 'Events/EventsStyle.swift': r'static let ',
    public_ui + 'Pulls/PullsStyle.swift': r'static let ',
    public_widgets + 'Views/WidgetParts.swift': r'Color\(\.sRGB, red: Double\(hex',
    public_ui + 'Account/AccountSignInSheet.swift': r'Color\.white\.ignoresSafeArea\(edges: \.bottom\)$',
    public_ui + 'Account/PublicWebView.swift': r'Color\.white$',
}
public_type_definition = station_design + 'StationTypography.swift'
public_motion_definition = station_design + 'PublicMotion.swift'

curve = re.compile(r'(?:(?<![\w)\]])|\bAnimation)\.(smooth|easeOut|easeInOut|spring|bouncy|snappy)\(')
stroke = re.compile(r'strokeBorder\(|\.stroke\(|\.border\(')
selection_state = re.compile(r'\b(is)?(selected|selection|picked|isOn|on|focused|focus|next|outlined|chosen|counted|current|active)\b',
                             re.IGNORECASE)
opening_if = re.compile(r'^\s*(\}\s*else\s+)?if\b')


def code(line):
    """The line without its trailing `//` comment."""
    return line.split('//', 1)[0]


def tied_to_selection(lines, index):
    """Whether the stroke on `lines[index]` is drawn for a selection: its own line reads a selection state, or an `if`
    on one of the two lines above (that opens the block it sits in) does."""
    if selection_state.search(code(lines[index])):
        return True
    return any(opening_if.match(lines[above]) and selection_state.search(code(lines[above]))
               for above in range(max(0, index - 2), index))

problems = []
for directory in scan_roots:
    for path in sorted((root / directory).rglob("*.swift")):
        relative = path.relative_to(root)
        if "Fixture" in path.name or set(relative.parts) & {".build", "Tests", "TestSupport"}:
            continue
        filename = relative.as_posix()
        lines = path.read_text().splitlines()
        for index, line in enumerate(lines):
            if "// style: allow" in line:
                continue
            source = code(line)
            for pattern, rule in rules:
                if rule.endswith("PublicColor") and re.match(public_color_definitions.get(filename, r'(?!)'), source.strip()):
                    continue
                if rule.startswith("system font") and filename == public_type_definition:
                    continue
                if re.search(pattern, source):
                    problems.append(f"{filename}:{index + 1}: {rule}")
            curve_definition = (
                filename == public_motion_definition and "static let " in source
                or filename == station_design + "PublicHeadSettle.swift" and re.search(r'(self = |case )\.spring\(', source)
            )
            if curve.search(source) and not curve_definition:
                problems.append(f"{filename}:{index + 1}: inline animation curve: use PublicMotion")
            if stroke.search(source) and tied_to_selection(lines, index):
                problems.append(f"{filename}:{index + 1}: show selection with a fill")

if problems:
    sys.exit("\n".join(problems))
print("Style check passed.")
