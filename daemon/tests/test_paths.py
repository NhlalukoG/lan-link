import os
import tempfile
import unittest
from pathlib import Path

from lanlink.paths import (
    FileBrowserError,
    is_denied_relative_path,
    normalize_relative_path,
    resolve_safe_path,
)


class PathJailTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.home = Path(self.tmp.name)
        os.environ["LANLINK_HOME"] = str(self.home)
        (self.home / "docs").mkdir()
        (self.home / "docs" / "note.txt").write_text("hello", encoding="utf-8")

    def tearDown(self) -> None:
        self.tmp.cleanup()
        os.environ.pop("LANLINK_HOME", None)

    def test_normalize_rejects_absolute_and_dotdot(self) -> None:
        with self.assertRaises(FileBrowserError):
            normalize_relative_path("/etc/passwd")
        with self.assertRaises(FileBrowserError):
            normalize_relative_path("../secret")
        self.assertEqual(normalize_relative_path("docs/note.txt"), "docs/note.txt")
        self.assertEqual(normalize_relative_path(""), "")

    def test_resolve_stays_under_home(self) -> None:
        rel, abs_path, root = resolve_safe_path("docs/note.txt")
        self.assertEqual(rel, "docs/note.txt")
        self.assertEqual(abs_path, self.home / "docs" / "note.txt")
        self.assertEqual(root, self.home.resolve())

    def test_denied_secrets(self) -> None:
        self.assertTrue(is_denied_relative_path(".ssh/id_rsa"))
        self.assertTrue(is_denied_relative_path(".aws/credentials"))
        self.assertTrue(is_denied_relative_path(".env"))
        self.assertFalse(is_denied_relative_path("docs/note.txt"))


if __name__ == "__main__":
    unittest.main()
