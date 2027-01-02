import plistlib
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


SCRIPT = Path(__file__).with_name("check-style.py")
PUBLIC_UI = "Packages/StationPublicUI/Sources/StationPublicUI/"
CORE = "Packages/StationCore/Sources/StationCore/"
WIDGETS = "Packages/StationPublicWidgets/Sources/StationPublicWidgets/"
DESIGN_KIT = "Packages/StationDesignKit/Sources/StationDesignKit/"


class CheckStyleTests(unittest.TestCase):
    def run_check(self, files):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for relative, content in files.items():
                path = root / relative
                path.parent.mkdir(parents=True, exist_ok=True)
                if isinstance(content, bytes):
                    path.write_bytes(content)
                else:
                    path.write_text(content)
            return subprocess.run(
                [sys.executable, str(SCRIPT), "--root", str(root)],
                capture_output=True,
                text=True,
            )

    def test_watch_tokens_are_the_only_watch_file_defining_colors_fonts_and_curves(self):
        tokens = "Apps/RiduStationWatch/Shared/WatchTokens.swift"
        definitions = "\n".join([
            "static let well = Color(.sRGB, red: 0.09, green: 0.09, blue: 0.1)",
            "static let figure = Font.system(.title2, weight: .semibold)",
            "static let settle = Animation.smooth(duration: 0.3)",
        ])
        result = self.run_check({tokens: definitions})
        self.assertEqual(result.returncode, 0, result.stderr)
        result = self.run_check({"Apps/RiduStationWatch/Sources/TodayPage.swift": definitions})
        self.assertEqual(result.returncode, 1)
        for rule in ("literal color", "system font", "inline animation curve"):
            self.assertIn(rule, result.stderr)
        result = self.run_check({tokens: "row.background(Color(red: 1, green: 0, blue: 0))"})
        self.assertIn("literal color", result.stderr)

    def test_broadcast_thumbnail_frame_sits_behind_the_artwork(self):
        path = PUBLIC_UI + "Today/TodayBroadcastDeck.swift"
        frame = "PublicSurface(shape: .rounded(10), paints: [], shadows: [.outer(0, 0, 0, 1, 0x000000FF)])"
        result = self.run_check({path: f"artwork.overlay {{ if isSelected {{ {frame} }} }}"})
        self.assertEqual(result.returncode, 1)
        self.assertIn("thumbnail frame: draw PublicSurface behind the artwork", result.stderr)
        result = self.run_check({path: f"artwork.publicSurface({frame})"})
        self.assertEqual(result.returncode, 0, result.stdout)

    def test_rejects_retired_chromatic_headings_and_mock_action_pills(self):
        result = self.run_check({
            PUBLIC_UI + "Today/TodayBroadcastDeck.swift": "title.shadow(color: PublicColor.titleGlitchCyan, radius: 0)",
            DESIGN_KIT + "StationDrawer.swift": "row.background { PublicSurface.heroActionPill }",
            PUBLIC_UI + "Events/EventDetailSheet.swift": "label.publicSurface(.drawerPill())",
            PUBLIC_UI + "Shell/SidebarPanel.swift": "gear.background(PublicColor.bezel, in: Circle())",
            PUBLIC_UI + "Codex/CodexScreen.swift": "pill.publicSurface(.glass())",
        })
        self.assertEqual(result.returncode, 1)
        self.assertIn("retired chromatic heading", result.stderr)
        self.assertEqual(result.stderr.count("mock glass action: use native interactive Liquid Glass"), 4)

    def test_search_controls_use_one_layer_of_station_glass(self):
        field = PUBLIC_UI + "Kit/Search/SearchField.swift"
        sort = PUBLIC_UI + "Kit/Deck/ViewSortMenu.swift"
        result = self.run_check({
            field: "background(.thinMaterial, in: shape)\n    .glassEffect(.clear.interactive(), in: shape)",
            sort: "menu.glassEffect(.regular.tint(PublicColor.black.opacity(0.55)), in: .circle)",
        })
        self.assertEqual(result.returncode, 1)
        self.assertIn(field, result.stderr)
        self.assertIn(sort, result.stderr)
        self.assertEqual(result.stderr.count("use Station glass"), 3)
        result = self.run_check({
            field: "field.glassEffect(.station, in: .capsule)",
            sort: "menu.stationInteractiveGlass(in: Circle())",
        })
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_liquid_glass_carries_no_painted_surface(self):
        path = PUBLIC_UI + "Kit/Search/SearchField.swift"
        washed = "\n".join([
            "HStack {",
            "    glyph.publicSurface(.slab())",
            "}",
            ".background { PublicMorphSurface(.searchGlass(focused: focused)) }",
            ".contentShape(.capsule)",
            ".glassEffect(.station, in: .capsule)",
            ".glassEffectID(\"field\", in: glass)",
            "label",
            "    .glassEffect(.station, in: .circle)",
            "    .publicSurface(.glass())",
        ])
        result = self.run_check({path: washed})
        self.assertEqual(result.returncode, 1)
        message = "Liquid Glass gets no painted wash; delete the PublicSurface background"
        self.assertIn(f"{path}:6: {message}", result.stderr)
        self.assertIn(f"{path}:9: {message}", result.stderr)
        self.assertEqual(result.stderr.count(message), 2)
        clean = "\n".join([
            "HStack {",
            "    glyph.publicSurface(.slab())",
            "}",
            ".contentShape(.capsule)",
            ".glassEffect(.station, in: .capsule)",
            ".glassEffectID(\"field\", in: glass)",
        ])
        result = self.run_check({path: clean})
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_sidebar_account_presents_without_closing_the_sidebar(self):
        path = PUBLIC_UI + "Shell/StationShell.swift"
        result = self.run_check({path: "shell.closeAndPerform { onOpenAccount(selection.wrappedValue) }"})
        self.assertEqual(result.returncode, 1)
        self.assertIn("sidebar Account: present directly from the Account button", result.stderr)
        result = self.run_check({path: "StationShellAccountHeader { onOpenAccount(selection.wrappedValue) }"})
        self.assertEqual(result.returncode, 0, result.stdout)

    def test_tektur_is_reserved_for_existing_crt_poster_titles(self):
        path = PUBLIC_UI + "Today/TodayBroadcastDeck.swift"
        result = self.run_check({
            path: 'StationDisplayHeading("The Finality of the Day")',
            PUBLIC_UI + "Agents/DomainsSheet.swift": 'Text("Yixuan").publicText(PublicType.rowTitle)',
        })
        self.assertEqual(result.returncode, 0, result.stderr)
        result = self.run_check({
            path: 'StationDisplayHeading("The Finality of the Day")\nStationDisplayHeading("42")',
            PUBLIC_UI + "Endgame/EndgameAfterglowSheet.swift": 'StationDisplayHeading("9 OF 9")',
            PUBLIC_UI + "Agents/DomainsSheet.swift": 'StationDisplayHeading("Yixuan")',
        })
        self.assertEqual(result.returncode, 1)
        self.assertEqual(result.stderr.count("Tektur is reserved for CRT poster headings"), 3)

    def test_pulls_plan_editor_rejects_display_fonts_in_regular_headers(self):
        path = PUBLIC_UI + "Pulls/PullsPlanEditor.swift"
        result = self.run_check({path: '''
StationDrawer(.heroPeek) {
    StationDisplayHeading(planID == nil ? "New Plan" : "Plan Avatar", size: 26)
    Text("Default Plan").font(Tektur.font(size: 26))
}
'''})
        self.assertEqual(result.returncode, 1)
        for line in (3, 4):
            self.assertIn(f"{path}:{line}: strict-3-font-law", result.stderr)
        self.assertIn("StationTypography", result.stderr)

        allowed = self.run_check({path: '''
StationDrawer(.heroPeek) {
    StationDrawerHeader(planID == nil ? "New Plan" : "Plan Avatar")
    Text("Default Plan").publicText(PublicType.rowTitle)
}
'''})
        self.assertEqual(allowed.returncode, 0, allowed.stderr)

    def test_pulls_custom_segments_leave_menu_and_date_pickers_available(self):
        path = PUBLIC_UI + "Pulls/PullsHistorySheet.swift"
        result = self.run_check({path: 'Picker("Channel", selection: $channel) { }\n    .pickerStyle(.segmented)\n'})
        self.assertEqual(result.returncode, 1)
        self.assertIn(f"{path}:2: stock segmented picker: use StationSegments", result.stderr)
        allowed = self.run_check({
            path: 'StationSegments(title: "Channel", options: options, selection: $channel)\n'
                  'Picker("Goal", selection: $goal) { }.pickerStyle(.menu)\nDatePicker("Save until", selection: $date)\n',
            PUBLIC_UI + "Agents/AgentsScreen.swift": 'Picker("Sort", selection: $sort) { }.pickerStyle(.segmented)\n',
        })
        self.assertEqual(allowed.returncode, 0, allowed.stderr)

    def test_top_drawer_rejects_the_plan_editor_save_action(self):
        button = 'SwiftUI.Button(planID == nil ? "Start Plan" : "Save Avatar", action: save)'
        path = PUBLIC_UI + "Pulls/PullsInstrument.swift"
        result = self.run_check({path: f'''VStack {{
    Button {{ open(row.destination) }} label: {{ Text(row.destination.title) }}
    {button}
}}'''})
        self.assertEqual(result.returncode, 1)
        self.assertIn(f"{path}:3: top-drawer-overview-only", result.stderr)
        self.assertEqual(result.stderr.count("top-drawer-overview-only"), 1)
        allowed = self.run_check({PUBLIC_UI + "Pulls/PullsPlanEditor.swift": button})
        self.assertEqual(allowed.returncode, 0, allowed.stderr)

    def test_top_drawer_allows_overviews_and_navigation(self):
        result = self.run_check({
            PUBLIC_UI + "Agents/AgentsInstrument.swift": "TopDrawerJump(to: .domains, go: go) { Text(title) }",
            PUBLIC_UI + "Today/TodayInstrument.swift": '''
VStack {
    Text("Battery")
    Picker("Meter", selection: $face) { Text("Levels").tag(0) }
    DisclosureGroup("Details", isExpanded: $expanded) { Text(status) }
    NavigationLink("History", value: Route.history)
    // style: allow-top-drawer-nav: Expands the drawer to show activity history.
    Button("More history") { setDetent(.expanded) }
    Button(action: openDay) { Text("Today") } // style: allow-top-drawer-nav: Opens the selected day.
    Text("Button(action: save)")
    // Button("Save") { save() }
}
''',
        })
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_top_drawer_rejects_an_action_button_beside_its_jumps(self):
        path = PUBLIC_UI + "Agents/AgentsInstrument.swift"
        result = self.run_check({path: '''VStack {
    TopDrawerJump(to: .domains, go: go) { Text("Area Patrol") }
    Button(action: action) { Text("Refresh") }
}'''})
        self.assertEqual(result.returncode, 1)
        self.assertIn(f"{path}:3: top-drawer-overview-only", result.stderr)

    def test_top_drawer_requires_a_reason_on_the_button(self):
        path = PUBLIC_UI + "Today/TodayInstrument.swift"
        for prefix in (
            "// style: allow-top-drawer-nav:  \n",
            "// style: allow: old bypass\n",
            "// style: allow-top-drawer-nav: Opens another screen.\n\n",
            "/*\n// style: allow-top-drawer-nav: Opens another screen.\n*/\n",
        ):
            with self.subTest(prefix=prefix):
                result = self.run_check({path: prefix + '''Button<Text>\n(
    "Check in", systemImage: "calendar.badge.checkmark"
) { Task { await station.signCheckIn() } }'''})
                self.assertEqual(result.returncode, 1)
                self.assertIn("top-drawer-overview-only", result.stderr)

    def test_navigation_justification_does_not_waive_other_rules(self):
        result = self.run_check({PUBLIC_UI + "Today/TodayInstrument.swift": '''
Button("History") { open(Dictionary(uniqueKeysWithValues: days)) }.cornerRadius(8) // style: allow-top-drawer-nav: Opens history.
'''})
        self.assertEqual(result.returncode, 1)
        self.assertIn("unguarded Dictionary(uniqueKeysWithValues:)", result.stderr)
        self.assertIn("literal radius: use PublicRadius", result.stderr)
        self.assertNotIn("top-drawer-overview-only", result.stderr)

    def test_unwired_feature_entry_points_require_their_waivers(self):
        for relative, declaration, issue in (
            ("Companion/AgentKitClient.swift", "public struct AgentKitClient: Sendable {}", "GAR-6"),
            ("Companion/ShiyuCycleClient.swift", "public struct ShiyuCycleClient: Sendable {}", "GAR-6"),
            ("Endgame/RosterPullAdvisor.swift", "public struct RosterPullAdvisor: Sendable {}", "GAR-15"),
            ("Endgame/EndgameTeamAllocator.swift", "public struct EndgameTeamAllocator: Sendable {}", "GAR-15"),
        ):
            path = CORE + relative
            with self.subTest(path=path):
                waived = self.run_check({path: f"// style: allow-unwired({issue}, expires: 2099-01-01)\n{declaration}"})
                self.assertEqual(waived.returncode, 0, waived.stderr)
                unwaived = self.run_check({path: declaration})
                self.assertEqual(unwaived.returncode, 1)
                self.assertIn(f"{path}:1: anti-void-unwired-client: {Path(path).stem}", unwaived.stderr)

    def test_client_waivers_expire_and_must_be_above_the_declaration(self):
        path = CORE + "Feature/SampleClient.swift"
        declaration = "public final class SampleClient {}"
        for annotation in (
            "// style: allow-unwired(GAR-20, expires: 2000-01-01)\n",
            "// style: allow-unwired(GAR-20, expires: 2099-02-30)\n",
            "// style: allow-unwired(GAR-20, expires: 2099-01-01)\n\n",
            "/*\n// style: allow-unwired(GAR-20, expires: 2099-01-01)\n*/\n",
        ):
            with self.subTest(annotation=annotation):
                result = self.run_check({path: annotation + declaration})
                self.assertEqual(result.returncode, 1)
                self.assertIn("anti-void-unwired-client: SampleClient", result.stderr)

    def test_only_ui_or_widget_code_can_reference_a_client(self):
        path = CORE + "Feature/Clients.swift"
        files = {
            path: "public actor GearCodexClient {}\npublic enum WidgetClient {}\nstruct InternalClient {}",
            CORE + "Feature/Store.swift": "let core = GearCodexClient.self",
            PUBLIC_UI + "Fixture/PublicFixture+Gear.swift": "let fixture = GearCodexClient()",
            PUBLIC_UI + "Feature/Gear.swift": '''
// GearCodexClient()
/* nested /* comment */ GearCodexClient() */
let name = "GearCodexClient"
let type = OldGearCodexClient.self
''',
            WIDGETS + "Board/Widget.swift": "let widget = WidgetClient.self",
        }
        result = self.run_check(files)
        self.assertEqual(result.returncode, 1)
        self.assertIn(f"{path}:1: anti-void-unwired-client: GearCodexClient", result.stderr)
        self.assertEqual(result.stderr.count("anti-void-unwired-client"), 1)

        files[PUBLIC_UI + "Feature/Gear.swift"] = "let gear: StationCore.GearCodexClient = .init()"
        allowed = self.run_check(files)
        self.assertEqual(allowed.returncode, 0, allowed.stderr)

    def test_law_1_rejects_retired_sheet_wrappers_without_bypass(self):
        cases = [
            ("PublicSheet", 'PublicSheet("Title") { EmptyView() } // style: allow'),
            ("CompanionSheet", 'CompanionSheet("Title") { EmptyView() } // style: allow'),
            ("OfflineNavStatusWindow", 'OfflineNavStatusWindow(saved: Date()) // style: allow'),
        ]
        for name, line in cases:
            with self.subTest(wrapper=name):
                result = self.run_check({PUBLIC_UI + "Feature/SampleView.swift": f"struct Sample {{ var body: some View {{ {line} }} }}\n"})
                self.assertEqual(result.returncode, 1)
                self.assertIn("retired sheet wrapper", result.stderr)

    def test_law_2_rejects_raw_presentation_outside_drawer_api(self):
        modifiers = [
            ".presentationDetents([.medium, .large]) // style: allow",
            ".presentationBackground(PublicColor.ground) // style: allow",
            ".presentationBackground { PublicColor.ground }",
            ".presentationDragIndicator(.visible) // style: allow",
            ".presentationCornerRadius(38) // style: allow",
        ]
        for modifier in modifiers:
            with self.subTest(modifier=modifier):
                result = self.run_check({PUBLIC_UI + "Feature/SampleSheet.swift": f"struct Sample {{ var body: some View {{ EmptyView(){modifier} }} }}\n"})
                self.assertEqual(result.returncode, 1)
                self.assertIn("raw presentation modifier", result.stderr)

        allowed = self.run_check({
            DESIGN_KIT + "StationDrawer.swift": "struct StationDrawer { var body: some View { EmptyView().presentationDetents([.large]).presentationDragIndicator(.visible) } }\n",
            DESIGN_KIT + "StationModal.swift": "struct StationModal { var body: some View { EmptyView().presentationDetents([.large]).presentationBackground { EmptyView() } } }\n",
        })
        self.assertEqual(allowed.returncode, 0, allowed.stderr)

    def test_law_3_rejects_drawer_close_chrome_outside_modal_allowlist(self):
        patterns = [
            'Button(role: .close) {} // style: allow',
            'ToolbarItem(placement: .cancellationAction) { Button("Cancel") {} } // style: allow',
            'Image(systemName: "xmark") // style: allow',
        ]
        for snippet in patterns:
            with self.subTest(snippet=snippet):
                result = self.run_check({PUBLIC_UI + "Feature/SampleSheet.swift": f"struct Sample {{ var body: some View {{ {snippet} }} }}\n"})
                self.assertEqual(result.returncode, 1)
                self.assertIn("drawer close chrome", result.stderr)

        allowed = self.run_check({
            PUBLIC_UI + "Codex/CodexScreen.swift": 'struct Codex { var body: some View { Image(systemName: "xmark.circle.fill") } }\n',
            PUBLIC_UI + "Account/AccountSignInSheet.swift": 'struct SignIn { var body: some View { StationModal("Sign in") { EmptyView() } leading: { Button(role: .close) {} } } }\n',
            PUBLIC_UI + "Pulls/PullsEditSheets.swift": 'struct Wallet { var body: some View { StationModal("Wallet") { EmptyView() } leading: { Button(role: .cancel) {} } } }\n',
        })
        self.assertEqual(allowed.returncode, 0, allowed.stderr)

    def test_law_4_rejects_title_bars_in_drawers_and_allows_roots_and_modals(self):
        modifiers = [
            '.navigationTitle("Details") // style: allow',
            '.toolbarTitleDisplayMode(.inline) // style: allow',
            '.toolbar(removing: .title) // style: allow',
            '.navigationSubtitle("Sub") // style: allow',
        ]
        for modifier in modifiers:
            with self.subTest(modifier=modifier):
                result = self.run_check({
                    PUBLIC_UI + "Feature/SampleDrawer.swift": f"struct Sample {{ var body: some View {{ StationDrawer(.fitted) {{ EmptyView(){modifier} }} }} }}\n",
                })
                self.assertEqual(result.returncode, 1)
                self.assertIn("drawer title bar", result.stderr)

        allowed = self.run_check({
            PUBLIC_UI + "Feature/RootScreen.swift": 'struct Root { var body: some View { NavigationStack { EmptyView().navigationTitle("Root").toolbarTitleDisplayMode(.inline) } } }\n',
            PUBLIC_UI + "Account/AccountSignInSheet.swift": 'struct SignIn { var body: some View { StationModal("Sign in") { EmptyView().navigationTitle("Sign in") } leading: { EmptyView() } } }\n',
        })
        self.assertEqual(allowed.returncode, 0, allowed.stderr)

    def test_law_5_rejects_navigation_stack_in_drawers_and_allows_roots_and_modals(self):
        for path in (
            PUBLIC_UI + "Feature/SampleSheet.swift",
            PUBLIC_UI + "Feature/InlineDrawer.swift",
            PUBLIC_UI + "Account/AccountColdStart.swift",
        ):
            with self.subTest(path=path):
                prefix = "StationDrawer(.workspace) { " if path.endswith("InlineDrawer.swift") else ""
                suffix = " }" if prefix else ""
                result = self.run_check({
                    path: f"struct Sample {{ var body: some View {{ {prefix}NavigationStack {{ EmptyView() }}{suffix} // style: allow }} }}\n",
                })
                self.assertEqual(result.returncode, 1)
                self.assertIn("drawer in a NavigationStack", result.stderr)

        allowed = self.run_check({
            PUBLIC_UI + "Feature/RootScreen.swift": "struct Root { var body: some View { NavigationStack { EmptyView() } } }\n",
            PUBLIC_UI + "Pulls/PullsEditSheets.swift": 'struct Edit { var body: some View { NavigationStack { EmptyView() } } }\n',
        })
        self.assertEqual(allowed.returncode, 0, allowed.stderr)

    def test_law_6_rejects_opaque_public_color_boxes_in_drawers_and_allows_hardware_files(self):
        for snippet in (
            "EmptyView().background(PublicColor.ground) // style: allow",
            "Circle().fill(PublicColor.lampOff) // style: allow",
        ):
            with self.subTest(snippet=snippet):
                result = self.run_check({
                    PUBLIC_UI + "Feature/SampleSheet.swift": f"struct Sample {{ var body: some View {{ StationDrawer(.heroPeek) {{ {snippet} }} }} }}\n",
                })
                self.assertEqual(result.returncode, 1)
                self.assertIn("opaque PublicColor box in a drawer", result.stderr)

        allowed = self.run_check({
            PUBLIC_UI + "Feature/HardwareWidget.swift": "struct Hardware { var body: some View { Circle().fill(PublicColor.lampOff).background(PublicColor.ground) } }\n",
            PUBLIC_UI + "Feature/GoodSheet.swift": "struct Good { var body: some View { StationDrawer(.heroPeek) { EmptyView().publicSurface(.drawerGroup()) } } }\n",
        })
        self.assertEqual(allowed.returncode, 0, allowed.stderr)

    def test_compliant_drawers_and_modals_pass(self):
        result = self.run_check({
            PUBLIC_UI + "Feature/HeroSheet.swift": """
struct HeroSheet {
    var body: some View {
        StationDrawer(.heroPeek) {
            VStack { EmptyView() }.stationHero().publicSurface(.drawerTile())
        }
    }
}
""",
            PUBLIC_UI + "Feature/CompactSheet.swift": """
struct CompactSheet {
    var body: some View {
        StationDrawer(.fitted) {
            StationDrawerHeader("Compact")
            EmptyView().publicSurface(.drawerGroup())
        }
    }
}
""",
            PUBLIC_UI + "Account/AccountSignInSheet.swift": """
struct AccountSignInSheet {
    var body: some View {
        StationModal("Sign in") {
            EmptyView().publicSurface(.well(radius: 0))
        } leading: {
            Button(role: .close) {}
        }
    }
}
""",
        })
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_plists_require_a_true_boolean_in_every_app(self):
        key = "CADisableMinimumFrameDurationOnPhone"
        for plist in ({}, {key: False}, {key: 1}, {key: "true"}, []):
            with self.subTest(plist=plist):
                result = self.run_check({
                    "Apps/Allowed/Info.plist": plistlib.dumps({key: True}, fmt=plistlib.FMT_BINARY),
                    "Apps/Rejected/Info.plist": plistlib.dumps(plist),
                })
                self.assertEqual(result.returncode, 1)
                self.assertIn("Apps/Rejected/Info.plist: promotion-120hz-plist", result.stderr)
                self.assertNotIn("Apps/Allowed/Info.plist", result.stderr)

        result = self.run_check({
            "Apps/First/Info.plist": plistlib.dumps({key: True}),
            "Apps/Second/Info.plist": plistlib.dumps({key: True}, fmt=plistlib.FMT_BINARY),
            "Extensions/Widget/Info.plist": plistlib.dumps({}),
            "Apps/Watch/Info.plist": plistlib.dumps({"WKApplication": True}),
        })
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_rejects_malformed_plists(self):
        result = self.run_check({"Apps/Sample/Info.plist": '<?xml version="1.0"?><plist><dict>'})
        self.assertEqual(result.returncode, 1)
        self.assertIn("Apps/Sample/Info.plist: promotion-120hz-plist", result.stderr)

    def test_all_swift_laws_reject_new_calls_with_or_without_an_inline_allow(self):
        cases = {
            "no-sync-snapshot-blur": ("window.drawHierarchy(in: bounds)", "CoreImage.CIContext(options: nil)"),
            "no-view-layer-shadow": (".shadow(color: tint, radius: 4)", ".shadow(.drop(radius: 4))"),
            "no-live-blur-or-mask": (".blur(radius: 1)", ".mask { shape }", ".mask(shape)"),
            "no-inline-formatter": (
                "DateFormatter()", "NumberFormatter()", "ISO8601DateFormatter()",
                "RelativeDateTimeFormatter()", "ByteCountFormatter()",
            ),
            "no-mainactor-image-decode": ("UIImage(data: bytes)", "AsyncImage(url: url)"),
            "no-path-subtracting": ("outline.subtracting(hole)",),
        }
        path = DESIGN_KIT + "SampleCanvas.swift"
        for rule, snippets in cases.items():
            for snippet in snippets:
                for suffix in ("", " // style: allow: benchmark"):
                    with self.subTest(rule=rule, snippet=snippet, suffix=suffix):
                        result = self.run_check({path: snippet + suffix})
                        self.assertEqual(result.returncode, 1)
                        self.assertIn(f"{path}:1: {rule}", result.stderr)

    def test_each_scroll_view_requires_hidden_indicators_without_a_bypass(self):
        path = PUBLIC_UI + "Feature/Sample.swift"
        for snippet in (
            "ScrollView { Text(title) } // style: allow: sample",
            "SwiftUI.ScrollView(.horizontal, showsIndicators: false) { Text(title) }",
            "ScrollView(content: { Text(title) })",
            "ScrollView { Text(title).scrollIndicators(.hidden) }",
            "ScrollView { Text(title) } /* .scrollIndicators(.hidden) */",
            "ScrollView { /* nested /* */ }.scrollIndicators(.hidden) */ Text(title) }",
            "ScrollView { Text(title) }; ScrollView { Text(title) }.scrollIndicators(.hidden)",
            "ScrollView { ScrollView { Text(title) } }.scrollIndicators(.hidden)",
            "ScrollView { Text(title) }.scrollIndicators(.hidden).scrollIndicators(.visible, axes: .vertical)",
            "typealias Scroller = ScrollView",
            "let scroll = ScrollView.init(content:)",
        ):
            with self.subTest(snippet=snippet):
                result = self.run_check({path: snippet})
                self.assertEqual(result.returncode, 1)
                self.assertIn(f"{path}:1: hidden-scroll-indicators", result.stderr)

    def test_public_head_wordmark_slot_requires_brush_wordmark(self):
        path = PUBLIC_UI + "Codex/CodexScreen.swift"
        head = """PublicHead(detent: detent, title: "x") {
    %s
} medium: {
    Text("body")
}"""
        result = self.run_check({path: head % 'Text("CODEX").publicText(.wordmark)'})
        self.assertEqual(result.returncode, 1)
        self.assertIn(f"{path}:1: public-head-brush-wordmark", result.stderr)
        result = self.run_check({path: head % "BrushWordmark(wordmark)"})
        self.assertEqual(result.returncode, 0, result.stderr)
        result = self.run_check({PUBLIC_UI + "Lab/PublicHeadLab.swift": head % 'Text("CODEX")'})
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_testflight_gate_does_not_allow_paper_links(self):
        path = PUBLIC_UI + "Lab/CeremonyLab.swift"
        result = self.run_check({path: '''
#if DEBUG || TESTFLIGHT
let url = "https://app.paper.design"
#endif
'''})
        self.assertEqual(result.returncode, 1)
        self.assertIn(f"{path}:3: Paper URL in non-DEBUG source", result.stderr)

    def test_testflight_gate_is_reserved_for_ceremony_lab(self):
        source = "#if DEBUG || TESTFLIGHT\nlet sample = true\n#endif"
        path = PUBLIC_UI + "Lab/CeremonyLab.swift"
        result = self.run_check({path: source})
        self.assertEqual(result.returncode, 0, result.stderr)
        path = PUBLIC_UI + "Lab/PublicKitLab.swift"
        result = self.run_check({path: source})
        self.assertEqual(result.returncode, 1)
        self.assertIn(f"{path}:1: TESTFLIGHT is reserved for Ceremony Lab", result.stderr)

    def test_scroll_views_with_hidden_indicators_pass(self):
        result = self.run_check({DESIGN_KIT + "Sample.swift": '''
let help = #"ScrollView { EmptyView() }.scrollIndicators(.visible)"#
/* nested /* */ ScrollView {} */
#if DEBUG
SwiftUI.ScrollView(
    axis,
    content: { Text("unmatched } and )") }
)
    .scrollIndicators( .hidden )
    .padding()
#endif
ScrollView {
    ScrollView(.horizontal) { Text(title) }.scrollIndicators(.hidden)
}
// Comment between the view and its modifier
.scrollIndicators(.hidden)
'''})
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_rejects_calls_at_former_promotion_exceptions(self):
        cases = [
            (PUBLIC_UI + "Codex/CodexStyle.swift", "DateFormatter()", "no-inline-formatter"),
            (PUBLIC_UI + "Endgame/EndgameFormat.swift", "DateFormatter()", "no-inline-formatter"),
            (PUBLIC_UI + "Fixture/PublicFixture+Pulls.swift", "DateFormatter()", "no-inline-formatter"),
            (PUBLIC_UI + "Pulls/PullsFormat.swift", "DateFormatter()", "no-inline-formatter"),
            (DESIGN_KIT + "CRTGlass.swift", ".blur(radius: 1)", "no-live-blur-or-mask"),
            (DESIGN_KIT + "OLEDChroma.swift", ".shadow(color: tint, radius: 4)", "no-view-layer-shadow"),
            (DESIGN_KIT + "StationDrawer.swift", ".shadow(color: tint, radius: 4)", "no-view-layer-shadow"),
            (PUBLIC_UI + "Today/TodayBroadcastDeck.swift", ".shadow(color: tint, radius: 4)", "no-view-layer-shadow"),
            (WIDGETS + "LiveActivity/PublicLiveActivityViews.swift", ".mask { segments }", "no-live-blur-or-mask"),
        ]
        for path, snippet, rule in cases:
            with self.subTest(path=path):
                result = self.run_check({path: snippet})
                self.assertEqual(result.returncode, 1)
                self.assertIn(f"{path}:1: {rule}", result.stderr)

    def test_matches_multiline_calls_and_only_exempts_the_canvas_filter_argument(self):
        path = PUBLIC_UI + "Feature/Sample.swift"
        result = self.run_check({path: """
context.addFilter(
    .shadow(color: tint, radius: 4, options: .shadowOnly)
)
context.addFilter(.blur(radius: 2)); view.blur(
    radius: 3
)
view.shadow(
    .drop(radius: 4)
)
let bitmap = UIKit.UIImage(
    data: bytes
)
"""})
        self.assertEqual(result.returncode, 1)
        self.assertIn(f"{path}:5: no-live-blur-or-mask", result.stderr)
        self.assertIn(f"{path}:8: no-view-layer-shadow", result.stderr)
        self.assertIn(f"{path}:11: no-mainactor-image-decode", result.stderr)
        self.assertNotIn(f"{path}:3:", result.stderr)
        self.assertEqual(result.stderr.count("no-live-blur-or-mask"), 1)

    def test_canvas_loops_reject_each_filtered_draw(self):
        path = PUBLIC_UI + "Today/TodayBroadcastDeck.swift"
        result = self.run_check({path: """Canvas { context, _ in
    context.addFilter(.shadow(color: glow, radius: 5))
    for rows in glyphs {
        for row in rows {
            context.fill(row, with: .color(ink))
        }
    }
    while running {
        var blurred = context
        blurred.addFilter(.blur(radius: 2))
        blurred.stroke(edge, with: .color(ink))
    }
}
"""})
        self.assertEqual(result.returncode, 1)
        for line in (5, 11):
            self.assertIn(f"{path}:{line}: no-filtered-canvas-loop", result.stderr)

    def test_canvas_accepts_one_filtered_draw_after_building_the_path(self):
        path = PUBLIC_UI + "Endgame/EndgameParts.swift"
        result = self.run_check({path: """Canvas { context, _ in
    var lit = Path()
    var glowing = context
    glowing.addFilter(.shadow(color: glow, radius: 4))
    for dot in dots {
        lit.addPath(dot)
        context.fill(track, with: .color(ink))
    }
    glowing.fill(lit, with: .color(ink))
}
"""})
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_public_surface_rejects_motion_in_cache_inputs(self):
        path = DESIGN_KIT + "OLEDChroma.swift"
        result = self.run_check({path: """func plate(tilt: Tilt, timeline: Time) -> some View {
    let position = tilt.roll / 15
    let band = chromaBand.map {
        Gradient.Stop(color: $0.color, location: $0.location + position)
    }
    let plate = PublicSurface(shape: .capsule, paints: [.linear(angle: 120, stops: band)])
    let key = PublicSurface(shape: .capsule, paints: [],
                            shadows: [.outer(0, 0, 4, 0, glow.opacity(timeline.phase))])
    return plate.overlay { key.offset(x: tilt.pitch) }
}
"""})
        self.assertEqual(result.returncode, 1)
        for line in (6, 7):
            self.assertIn(f"{path}:{line}: no-motion-surface-style", result.stderr)

    def test_public_surface_accepts_static_paints_with_a_motion_overlay(self):
        path = DESIGN_KIT + "OLEDChroma.swift"
        result = self.run_check({path: """func plate(tilt: Tilt) -> some View {
    let phase = tilt.roll / 15
    let stops = Self.causticStops
    return PublicSurface(shape: .capsule, paints: [.linear(angle: 120, stops: stops)])
        .overlay { caustic.offset(x: phase) }
}
"""})
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_public_surface_tracks_timeline_context_through_local_values(self):
        path = PUBLIC_UI + "Today/TodayBroadcastDeck.swift"
        result = self.run_check({path: """TimelineView(.animation) { tick in
    let progress = tick.date.timeIntervalSince(start)
    let shade = ink.opacity(progress)
    PublicSurface(shape: .capsule, paints: [.solid(shade)])
}
func still() -> some View {
    let shade = ink.opacity(0.5)
    return PublicSurface(shape: .capsule, paints: [.solid(shade)],
                         shadows: reduceMotion ? [] : [glow])
}
"""})
        self.assertEqual(result.returncode, 1)
        self.assertIn(f"{path}:4: no-motion-surface-style (1 > ceiling 0)", result.stderr)

    def test_allows_canvas_filters_static_formatter_caches_and_non_drawing_set_operations(self):
        result = self.run_check({
            DESIGN_KIT + "SampleCanvas.swift": """
context.addFilter(.shadow(color: tint, radius: 4, options: .shadowOnly))
let shadow: GraphicsContext.Filter = .shadow(
    color: tint.opacity(Double(alpha)),
    radius: 4,
    options: .shadowOnly
)
context.addFilter(shadow)
context.addFilter(
    .blur(radius: 3)
)
""",
            PUBLIC_UI + "Feature/Format.swift": """
enum Format {
    static let direct = Foundation.DateFormatter()
    private static let cached: NumberFormatter = {
        let formatter = NumberFormatter()
        if shouldGroup { formatter.usesGroupingSeparator = true }
        return formatter
    }()
    static func text() -> String { cached.string(from: 1) ?? "" }
}
let tokens = selected.subtracting(known)
let help = #"Use .blur(radius: 3), UIImage(data: bytes), or AsyncImage(url: url)"#
// CIContext()
/* .mask(ignored) */
""",
            "Packages/StationCore/Sources/StationCore/Storage.swift": "let bitmap = UIImage(data: bytes)",
            PUBLIC_UI.replace("Sources", "Tests") + "SampleTests.swift": "AsyncImage(url: url)",
        })
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_static_functions_and_closures_that_build_formatters_are_checked(self):
        path = PUBLIC_UI + "Feature/Format.swift"
        result = self.run_check({path: """enum Format {
    static func text() -> String { DateFormatter().string(from: date) }
    static var formatter: NumberFormatter { NumberFormatter() }
    static let build = { RelativeDateTimeFormatter() }
}
"""})
        self.assertEqual(result.returncode, 1)
        for line in (2, 3, 4):
            self.assertIn(f"{path}:{line}: no-inline-formatter", result.stderr)

    def test_scopes_snapshot_and_ui_laws_to_their_source_roots(self):
        calls = "let context = CIContext(); view.mask(shape)"
        for prefix in ("Apps/Sample/", DESIGN_KIT, PUBLIC_UI):
            with self.subTest(prefix=prefix):
                result = self.run_check({prefix + "FeatureFixture.swift": calls})
                self.assertEqual(result.returncode, 1)
                self.assertIn("no-sync-snapshot-blur", result.stderr)
                self.assertIn("no-live-blur-or-mask", result.stderr)

        for prefix in ("Extensions/Widget/", "Packages/StationPublicWidgets/Sources/Views/"):
            with self.subTest(prefix=prefix):
                result = self.run_check({prefix + "Widget.swift": calls})
                self.assertEqual(result.returncode, 1)
                self.assertNotIn("no-sync-snapshot-blur", result.stderr)
                self.assertIn("no-live-blur-or-mask", result.stderr)

    def test_path_subtraction_is_checked_in_drawing_utilities(self):
        path = PUBLIC_UI + "Feature/InsetShape.swift"
        result = self.run_check({path: """
func draw(context: inout GraphicsContext) {
    let ring = outline.subtracting(hole)
}
"""})
        self.assertEqual(result.returncode, 1)
        self.assertIn(f"{path}:3: no-path-subtracting", result.stderr)

    def test_today_page_menus_hang_off_uikit_on_ios(self):
        body = PUBLIC_UI + "Today/TodayBody.swift"
        result = self.run_check({
            body: """var hunt: some View {
    #if os(iOS)
    row.overlay { TodayCountMenu(max: 3, selection: clears) }
    #else
    Menu { picker } label: { row }
    #endif
}
var roster: some View {
    Menu("Agents") { list }
}
""",
            PUBLIC_UI + "Today/TodayScreen.swift": 'Menu("Actions", systemImage: "bolt.fill") { actions }',
            PUBLIC_UI + "Pulls/PullsBody.swift": "Menu { picker } label: { chip }",
        })
        self.assertEqual(result.returncode, 1)
        self.assertIn(f"{body}:9: no-today-swiftui-menu (1 > ceiling 0)", result.stderr)
        self.assertEqual(result.stderr.count("no-today-swiftui-menu"), 1, result.stderr)

    def test_per_file_ceilings_accept_current_debt_and_report_shrinks(self):
        path = PUBLIC_UI + "Events/EventsCodes.swift"
        for count in (0, 1, 2):
            with self.subTest(count=count):
                source = "; ".join(["view.blur(radius: 4)"] * count) + " // style: allow: existing effects"
                result = self.run_check({path: source})
                self.assertEqual(result.returncode, int(count > 1), result.stderr)
                if count == 0:
                    self.assertIn(f"{path}: no-live-blur-or-mask decreased from 1 to 0", result.stdout)
                elif count == 1:
                    self.assertNotIn(path, result.stdout)
                else:
                    self.assertIn(f"{path}:1: no-live-blur-or-mask (2 > ceiling 1)", result.stderr)

        fixtures = {
            DESIGN_KIT + "PublicDraw.swift": ("let ring: Path = outline.subtracting(hole)", "no-path-subtracting"),
            PUBLIC_UI + "Shell/SidebarPageEffects.swift": ("CIContext()", "no-sync-snapshot-blur"),
            PUBLIC_UI + "Shell/StationShell.swift": ("view.mask(shape)", "no-live-blur-or-mask"),
        }
        result = self.run_check({path: source for path, (source, _) in fixtures.items()})
        self.assertEqual(result.returncode, 1)
        for path, (_, rule) in fixtures.items():
            self.assertIn(f"{path}:1: {rule} (1 > ceiling 0)", result.stderr)

    def test_stale_brand_and_paper_doc_comments_apply_to_app_and_extension_sources(self):
        app_path = "Apps/RiduStation/Sources/About.swift"
        ext_path = "Extensions/RiduStationWidgets/Sources/Widget.swift"
        result = self.run_check({
            app_path: 'let title = "ZZZ Station"\n',
            ext_path: '/// Paper `123-abc` node\nstruct Widget {}\n',
        })
        self.assertEqual(result.returncode, 1)
        self.assertIn(f"{app_path}:1: stale brand 'ZZZ Station': use 'Ridu Station'", result.stderr)
        self.assertIn(f"{ext_path}:1: internal Paper node-ID comment: remove design-tool reference", result.stderr)


if __name__ == "__main__":
    unittest.main()
