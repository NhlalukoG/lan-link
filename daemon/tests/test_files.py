import os
import tempfile
import unittest
from pathlib import Path

from lanlink.files import (
    create_entry,
    download_file,
    list_directory,
    read_text_file,
    upload_file,
    write_text_file,
)
from lanlink.paths import FileBrowserError


class FileApiTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.home = Path(self.tmp.name)
        os.environ["LANLINK_HOME"] = str(self.home)
        (self.home / "docs").mkdir()
        note = self.home / "docs" / "note.txt"
        note.write_text("hello", encoding="utf-8")

    def tearDown(self) -> None:
        self.tmp.cleanup()
        os.environ.pop("LANLINK_HOME", None)

    def test_list_read_write(self) -> None:
        listing = list_directory("")
        names = [e["name"] for e in listing["entries"]]
        self.assertIn("docs", names)
        file_obj = read_text_file("docs/note.txt")
        self.assertEqual(file_obj["content"], "hello")
        saved = write_text_file("docs/note.txt", "hello world", file_obj["mtimeMs"])
        self.assertEqual(saved["content"], "hello world")

    def test_write_conflict(self) -> None:
        file_obj = read_text_file("docs/note.txt")
        with self.assertRaises(FileBrowserError) as ctx:
            write_text_file("docs/note.txt", "nope", file_obj["mtimeMs"] - 50)
        self.assertEqual(ctx.exception.status, 409)

    def test_upload_download(self) -> None:
        entry = upload_file("docs", "blob.bin", b"\x00\x01\x02")
        self.assertEqual(entry["path"], "docs/blob.bin")
        path, stat = download_file("docs/blob.bin")
        self.assertEqual(path.read_bytes(), b"\x00\x01\x02")
        self.assertEqual(stat.st_size, 3)

    def test_create_and_deny_ssh(self) -> None:
        created = create_entry("", "new.txt", "file")
        self.assertEqual(created["name"], "new.txt")
        (self.home / ".ssh").mkdir()
        listing = list_directory("")
        ssh = next(e for e in listing["entries"] if e["name"] == ".ssh")
        self.assertTrue(ssh["denied"])
        with self.assertRaises(FileBrowserError):
            list_directory(".ssh")


if __name__ == "__main__":
    unittest.main()
