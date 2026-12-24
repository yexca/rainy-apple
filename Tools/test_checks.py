"""Tests of the tools. They use sources made up here, not the repository."""

from __future__ import annotations

import json
import subprocess
import tempfile
import unittest
from pathlib import Path

import release
import simulator
from checks import boundaries, links, repository, sensitive, swift, texts

PLAYER = "Packages/RainyKit/Sources/RainyPlayer/Player.swift"
API = "Packages/RainyKit/Sources/RainyAPI/HTTP.swift"
TEST = "Packages/RainyKit/Tests/RainyPlayerTests/Tests.swift"
VIEW = "App/View.swift"


class SwiftTests(unittest.TestCase):
    def test_comments_and_strings_are_not_code(self) -> None:
        source = 'a // b "c"\n/* d /* e */ "f */ g("h // i") // j'
        self.assertEqual(swift.read(source).code.split(), ["a", "g(", ")"])
        self.assertEqual([literal.parts for literal in swift.read(source).literals], [("h // i",)])

    def test_a_string_is_split_at_its_interpolations(self) -> None:
        found = swift.read(r'Text("\(count(of: "a)")) of \(all) “x” \"y\"")')
        self.assertEqual([literal.parts for literal in found.literals], [("", " of ", ' “x” "y"'), ("a)",)])
        self.assertIn("count(of:", found.code)

    def test_raw_strings_keep_their_backslashes(self) -> None:
        found = swift.read(r'#"a\(b) "c" \#(d)"#')
        self.assertEqual(found.literals[0].parts, ('a\\(b) "c" ', ""))

    def test_a_long_string_loses_its_indentation(self) -> None:
        source = 'Text("""\n    One \\\n    line.\n      Two "lines".\n    """)'
        self.assertEqual(swift.read(source).literals[0].parts, ('One line.\n  Two "lines".',))

    def test_a_string_that_does_not_end_is_reported(self) -> None:
        for source in ['\n"open\n', '\n"""\nopen', '\n"\\(open"', "\n/* open"]:
            with self.subTest(source), self.assertRaises(swift.Unreadable) as raised:
                swift.read(source)
            self.assertEqual(raised.exception.line, 2)


class BoundaryTests(unittest.TestCase):
    def assert_finding(self, file: str, text: str, message: str) -> None:
        found = boundaries.check({file: text})
        self.assertEqual(len(found), 1, found)
        self.assertIn(message, found[0].message)

    def test_a_module_imports_only_what_it_may(self) -> None:
        self.assertEqual(boundaries.check({PLAYER: "import Foundation\nimport RainyModel\n// import AVFoundation"}), [])
        for text in [
            "import AVFoundation", "@preconcurrency import AVFoundation", "public import AVFoundation",
            "import class AVFoundation.AVPlayer", "#if os(iOS)\n  import AVFoundation\n#endif",
        ]:
            with self.subTest(text):
                self.assert_finding(PLAYER, text, "RainyPlayer may not import AVFoundation")
        self.assert_finding("Packages/RainyKit/Sources/RainyScreens/A.swift", "import SwiftUI", "import SwiftUI")

    def test_only_the_store_knows_the_database(self) -> None:
        text = "import Foundation\nimport GRDB"
        self.assertEqual(boundaries.check({"Packages/RainyKit/Sources/RainyStore/A.swift": text}), [])
        for module in ["RainyKit", "RainyScreens"]:
            with self.subTest(module):
                self.assert_finding(f"Packages/RainyKit/Sources/{module}/A.swift", text, "may not import GRDB")

    def test_a_new_module_needs_a_rule(self) -> None:
        self.assert_finding("Packages/RainyKit/Sources/RainyNew/A.swift", "import Foundation", "RainyNew is new")

    def test_combine_is_not_used_anywhere(self) -> None:
        for file in [PLAYER, VIEW, TEST]:
            with self.subTest(file):
                self.assert_finding(file, "import Combine", "imports Combine")

    def test_only_the_api_sends_requests(self) -> None:
        text = "let session = URLSession.shared"
        self.assertEqual(boundaries.check({API: text, TEST: text}), [])
        for file in [PLAYER, VIEW]:
            with self.subTest(file):
                self.assert_finding(file, text, "only RainyAPI sends requests")

    def test_the_package_has_no_text_for_people(self) -> None:
        text = 'let title = String(localized: "Title")'
        self.assertEqual(boundaries.check({VIEW: text}), [])
        self.assert_finding(PLAYER, text, "let the app word it")

    def test_an_unsafe_escape_needs_a_reason(self) -> None:
        for escape in ["final class A: @unchecked Sendable {}", "nonisolated(unsafe) var a = 1"]:
            with self.subTest(escape):
                self.assert_finding(PLAYER, f"import Foundation\n\n{escape}", "why it is safe")
                self.assertEqual(boundaries.check({PLAYER: f"// Never changes.\n@Something\n{escape}"}), [])
                self.assertEqual(boundaries.check({PLAYER: f"{escape} // Never changes."}), [])

    def test_no_third_party_package_but_the_known_one(self) -> None:
        manifest = "Packages/RainyKit/Package.swift"
        known = '.package(url: "https://github.com/groue/GRDB.swift", from: "7.0.0")'
        self.assertEqual(boundaries.check({manifest: known}), [])
        for other in [
            '.package(url: "a", from: "1.0.0")', '.package(path: "../A")',
            '.package(name: "A", url: "b", from: "1.0.0")',
            '.package(url: "https://github.com/groue/GRDB.swift.example/A", from: "1.0.0")',
            '.package(url: address, from: "1.0.0") // url: "https://github.com/groue/GRDB.swift"',
        ]:
            with self.subTest(other):
                self.assert_finding(manifest, other, "maintainer")
                self.assert_finding(manifest, f"{known},\n{other}", "maintainer")
        self.assert_finding("A.xcodeproj/project.pbxproj", "isa = XCRemoteSwiftPackageReference;", "maintainer")

    def test_the_project_has_no_settings_of_its_own(self) -> None:
        project = "Rainy.xcodeproj/project.pbxproj"
        self.assertEqual(boundaries.check({project: "buildSettings = {\n\t\t\t};"}), [])
        self.assert_finding(project, "buildSettings = {\n\t\t\t\tA = B;\n\t\t\t};", "Config/")

    def test_plain_http_is_not_open_to_everything(self) -> None:
        self.assertEqual(boundaries.check({"App/Info.plist": "<key>NSAllowsArbitraryLoadsForMedia</key>"}), [])
        self.assert_finding("App/Info.plist", "<key>NSAllowsArbitraryLoads</key>", "plain HTTP")


def unit(value: str, state: str = "translated") -> dict:
    return {"stringUnit": {"state": state, "value": value}}


def entry(chinese: dict, japanese: dict, **others: dict) -> dict:
    return {"localizations": {"zh-Hans": chinese, "ja": japanese, **others}}


class TextTests(unittest.TestCase):
    def check(self, strings: dict, code: str, info: str = "") -> list[str]:
        found = texts.check({
            texts.CATALOG: json.dumps({"strings": strings}, ensure_ascii=False, indent=2),
            texts.INFO_CATALOG: json.dumps({"strings": {}}),
            texts.INFO: info,
            VIEW: code,
        })
        return [finding.message for finding in found]

    def test_a_translated_text_passes(self) -> None:
        strings = {"Play": entry(unit("播放"), unit("再生")), "%@": {"shouldTranslate": False}}
        self.assertEqual(self.check(strings, r'Button("Play", systemImage: "play.fill"); Text("\(name)")'), [])

    def test_a_missing_translation_is_found(self) -> None:
        code = 'Text("Play")'
        self.assertEqual(self.check({"Play": {"localizations": {"ja": unit("再生")}}}, code), ["“Play” has no zh-Hans"])
        for japanese in [unit("再生", state="needs_review"), unit(" ")]:
            found = self.check({"Play": entry(unit("播放"), japanese)}, code)
            self.assertEqual(found, ["“Play” is not translated to ja"])
        self.assertEqual(self.check({"Play": entry(unit("播放"), {})}, code), ["“Play” has no text in ja"])

    def test_placeholders_match(self) -> None:
        key, code = "%@ of %lld", r'Text("\(name) of \(count)")'
        self.assertEqual(self.check({key: entry(unit("%2$lld 之 %1$@"), unit("%@ / %lld"))}, code), [])
        for chinese in ["%@", "%2$@ %1$lld", "%lld %@"]:
            found = self.check({key: entry(unit(chinese), unit("%@ / %lld"))}, code)
            self.assertEqual(found, [f"“{key}” has other placeholders in zh-Hans"], chinese)

    def test_one_of_something_may_leave_out_the_number(self) -> None:
        plural = {"variations": {"plural": {"one": unit("One song"), "other": unit("%lld songs")}}}
        strings = {"%lld songs": entry(unit("%lld 首"), unit("%lld曲"), en=plural)}
        self.assertEqual(self.check(strings, r'Text("\(count) songs")'), [])
        plural["variations"]["plural"]["other"] = unit("%@ songs")
        self.assertEqual(self.check(strings, r'Text("\(count) songs")'), ["“%lld songs” has other placeholders in en"])

    def test_substitutions_count_as_their_argument(self) -> None:
        forms = {"variations": {"plural": {"one": unit("%arg song"), "other": unit("%arg songs")}}}
        english = {
            **unit("%#@songs@ of %2$lld"),
            "substitutions": {"songs": {"argNum": 1, "formatSpecifier": "lld", **forms}},
        }
        strings = {"%lld songs of %lld": entry(unit("%lld %lld"), unit("%lld %lld"), en=english)}
        self.assertEqual(self.check(strings, r'Text("\(a) songs of \(b)")'), [])

    def test_a_text_that_is_not_in_the_catalog_is_found(self) -> None:
        for code, shown in [
            ('Text("Play")', "Play"), (r'Text("\(count) songs")', "… songs"),
            (r'Text(isOn ? "On" : "\(a ? "Off" : "")")', "On"),
        ]:
            self.assertIn(f"“{shown}” is not in {texts.CATALOG}", self.check({}, code))

    def test_what_nobody_reads_is_not_a_text(self) -> None:
        code = r'''
            Image(systemName: "star.fill"); @AppStorage("songSort") var a = ""
            Text(verbatim: "Not translated"); Text(verbatim: "·"); let key = "\(pixels) \(cover)" // "Comment"
        '''
        self.assertEqual(self.check({}, code), [])

    def test_a_text_that_is_not_used_is_found(self) -> None:
        self.assertEqual(self.check({"Play": entry(unit("播放"), unit("再生"))}, ""), ["“Play” is not used by the app"])

    def test_the_system_is_told_why_in_every_language(self) -> None:
        found = self.check({}, "", info="<key>NSCameraUsageDescription</key>")
        self.assertEqual(found, ["NSCameraUsageDescription of App/Info.plist is missing"])

    def test_a_broken_catalog_is_found(self) -> None:
        found = texts.check({texts.CATALOG: "{", texts.INFO_CATALOG: json.dumps({"strings": {}})})
        self.assertEqual([finding.message for finding in found], ["is not a string catalog: JSONDecodeError"])


class LinkTests(unittest.TestCase):
    def check(self, page: str) -> list[str]:
        guide = "# Guide\n## The `App`: a *Look*\n## Again\n## Again\n```\n# Not a heading\n```\n"
        found = links.check({"README.md": page, "docs/guide.md": guide, "docs/image.png": None})
        return [finding.message for finding in found]

    def test_links_that_lead_somewhere_pass(self) -> None:
        for target in [
            "docs/guide.md", "docs/", "docs/image.png", "https://example.com/a#b", "#here",
            "docs/guide.md#the-app-a-look", "docs/guide.md#again-1",
        ]:
            with self.subTest(target):
                self.assertEqual(self.check(f"# Here\n[a]({target})"), [])

    def test_links_that_lead_nowhere_are_found(self) -> None:
        for target in [
            "docs/gone.md", "docs/Guide.md", "../outside.md", "#gone", "docs/guide.md#gone",
            "docs/guide.md#not-a-heading", "docs/guide.md#again-2",
        ]:
            with self.subTest(target):
                self.assertEqual(len(self.check(f"# Here\n[a]({target})")), 1)

    def test_code_has_no_links(self) -> None:
        self.assertEqual(self.check("`[a](gone.md)`\n```\n[a](gone.md)\n```"), [])


class SensitiveTests(unittest.TestCase):
    # What must be found is put together here, or the check would find it in this file.
    def check(self, *line: str) -> list[str]:
        return [finding.message for finding in sensitive.check({"a.swift": "".join(line)})]

    def test_made_up_values_pass(self) -> None:
        for line in [
            'URL(string: "https://music.example.com:8443/api")', 'let url = "http://127.0.0.1:\\(port)"',
            'let url = "https://\\(host)/api"', "192.0.2.7", "http://[::1]:80", "someone@example.com",
            'password: "right"', 'token: "test-token-of-an-account"', "RAINY_TEST_PASSWORD=$PASSWORD",
            "DEVELOPMENT_TEAM = ABCDE12345", 'case .password: "Sign in to your music library."',
            "let token = response.cookies.first", "icon@2x.png", "/Users/Shared/",
        ]:
            with self.subTest(line):
                self.assertEqual(self.check(line), [])

    def test_real_ones_are_found(self) -> None:
        token = "Ab3" + "xY_9-" * 8
        for message, line in [
            ("token or a key", [token]),
            ("token or a key", ["ghp", "_", "a1" * 18]),
            ("token or a key", ["-----BEGIN ", "PRIVATE KEY-----"]),
            ("with a value", ['password = "', 'correcthorse"']),
            ("with a value", ['var token: String = "', 'correcthorse"']),
            ("with a value", ['"password": "', 'correcthorse"']),
            ("with a value", ["RAINY_TEST_PASSWORD=", "correcthorse"]),
            ("developer's team", ["DEVELOPMENT_TEAM = ", "Z9Y8X7W6V5"]),
            ("home folder", ["/Users/", "somebody/Music"]),
            ("home folder", ["C:\\Users\\", "somebody"]),
            ("names a server", ["https://", "music.somebody.dev/api"]),
            ("names a server", ["https://", "name:word@", "music.somebody.dev"]),
            ("names a server", ["http://", "homeserver:7650"]),
            ("names a server", ["192.168.", "7.20"]),
            ("names a server", ["http://[fd12:", ":7]:7650"]),
            ("mail address", ["somebody@", "mail.dev"]),
        ]:
            with self.subTest(message, line=line):
                found = self.check(*line)
                self.assertEqual(len(found), 1, found)
                self.assertIn(message, found[0])

    def test_a_finding_does_not_repeat_the_value(self) -> None:
        found = sensitive.check({"a.md": "\nhttps://" + "music.somebody.dev"})
        self.assertNotIn("somebody", str(found[0]))
        self.assertTrue(str(found[0]).startswith("a.md:2: "))

    def test_files_that_stay_out(self) -> None:
        for file in [".env", ".env.local", "Config/Local.xcconfig", "AGENTS.local.md", "a/key.p8", "build.log"]:
            with self.subTest(file):
                self.assertEqual(len(sensitive.check({file: None})), 1)
        self.assertEqual(sensitive.check({"Config/App.xcconfig": "", "AGENTS.md": ""}), [])


class ReleaseTests(unittest.TestCase):
    sources = {release.SETTINGS: "// Shared.\nMARKETING_VERSION = 1.10.0\n", "docs/history/v1.10.0.md": "A note.\n"}

    def test_the_version_comes_from_the_settings(self) -> None:
        self.assertEqual(release.version({release.SETTINGS: self.sources[release.SETTINGS]}), "1.10.0")
        self.assertEqual(release.version(self.sources, "v1.10.0"), "1.10.0")

    def test_a_tag_that_is_not_ready_is_refused(self) -> None:
        for tag, changes, problem in [
            ("v1.1.0", {}, "is not the version"), ("1.10.0", {}, "is not the version"),
            ("v1.10.0", {"docs/history/v1.10.0.md": "\n"}, "no release note"),
            ("v1.10.0", {release.SETTINGS: "MARKETING_VERSION = 1.10"}, "no MARKETING_VERSION"),
        ]:
            with self.subTest(problem), self.assertRaisesRegex(ValueError, problem):
                release.version({**self.sources, **changes}, tag)


class SimulatorTests(unittest.TestCase):
    prefix = "com.apple.CoreSimulator.SimRuntime."

    def test_it_is_an_iphone_on_the_newest_ios(self) -> None:
        devices = {
            self.prefix + "iOS-26-9": [{"name": "iPhone 17", "udid": "old"}],
            self.prefix + "iOS-26-10": [{"name": "iPad mini", "udid": "pad"}, {"name": "iPhone 17", "udid": "new"}],
            self.prefix + "iOS-27-0": [{"name": "iPad mini", "udid": "pad"}],
            self.prefix + "watchOS-28-0": [{"name": "iPhone of a watch", "udid": "watch"}],
        }
        self.assertEqual(simulator.destination(devices), "platform=iOS Simulator,id=new")

    def test_there_may_be_none(self) -> None:
        self.assertIsNone(simulator.destination({self.prefix + "iOS-27-0": []}))


class RepositoryTests(unittest.TestCase):
    def test_new_files_count_and_ignored_ones_do_not(self) -> None:
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            subprocess.run(["git", "init", "--quiet"], cwd=root, check=True)
            (root / ".gitignore").write_bytes(b"ignored.md\n")
            (root / "ignored.md").write_bytes(b"")
            (root / "曲.md").write_bytes("一\r\n二".encode())
            (root / "cover.png").write_bytes(b"\x89PNG\0")
            self.assertEqual(
                repository.load(root), {".gitignore": "ignored.md\n", "曲.md": "一\n二", "cover.png": None}
            )

    def test_a_folder_without_git_is_an_error_and_not_a_pass(self) -> None:
        with tempfile.TemporaryDirectory() as folder, self.assertRaises(subprocess.CalledProcessError):
            repository.load(Path(folder))


if __name__ == "__main__":
    unittest.main()
