import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


SCRIPT = Path(__file__).with_name("check-style.py")
PUBLIC_UI = "Packages/StationPublicUI/Sources/StationPublicUI/"
DESIGN_KIT = "Packages/StationDesignKit/Sources/StationDesignKit/"


class CheckStyleDrawerLawsTests(unittest.TestCase):
    def run_check(self, files):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for relative, content in files.items():
                path = root / relative
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(content)
            return subprocess.run(
                [sys.executable, str(SCRIPT), "--root", str(root)],
                capture_output=True,
                text=True,
            )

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


if __name__ == "__main__":
    unittest.main()
