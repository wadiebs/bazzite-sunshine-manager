import os
import subprocess
import tempfile
import unittest
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[1]
UNDO_SCRIPT = REPO_ROOT / "scripts" / "sunshine-session-undo.sh"


class SessionCommandTests(unittest.TestCase):
    def make_helper(self, directory: Path, name: str, exit_code: int = 0) -> Path:
        helper = directory / name
        helper.write_text(
            "#!/usr/bin/env bash\n"
            "printf '%s:%s\\n' \"${0##*/}\" \"$*\" >>\"$CAPTURE_FILE\"\n"
            f"exit {exit_code}\n",
            encoding="utf-8",
        )
        helper.chmod(0o755)
        return helper

    def test_dispatches_composable_arguments_to_both_helpers(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            steam = self.make_helper(root, "steam-helper")
            heroic = self.make_helper(root, "heroic-helper")
            capture = root / "calls"
            env = {
                **os.environ,
                "XDG_STATE_HOME": str(root / "state"),
                "CAPTURE_FILE": str(capture),
                "SUNSHINE_STEAM_CLOSE_SCRIPT": str(steam),
                "SUNSHINE_HEROIC_CLOSE_SCRIPT": str(heroic),
            }
            result = subprocess.run(
                [
                    str(UNDO_SCRIPT), "--all", "--keep-steam-client",
                    "--include-heroic-runners", "--force", "--timeout", "4",
                ],
                env=env,
                capture_output=True,
                text=True,
                timeout=5,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(capture.read_text(encoding="utf-8").splitlines(), [
                "steam-helper:--timeout 4 --keep-client --kill",
                "heroic-helper:--timeout 4 --include-runners --kill",
            ])

    def test_runs_second_helper_and_returns_failure_when_first_fails(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            steam = self.make_helper(root, "steam-helper", exit_code=7)
            heroic = self.make_helper(root, "heroic-helper")
            capture = root / "calls"
            env = {
                **os.environ,
                "XDG_STATE_HOME": str(root / "state"),
                "CAPTURE_FILE": str(capture),
                "SUNSHINE_STEAM_CLOSE_SCRIPT": str(steam),
                "SUNSHINE_HEROIC_CLOSE_SCRIPT": str(heroic),
            }
            result = subprocess.run(
                [str(UNDO_SCRIPT), "--all", "--timeout", "0"],
                env=env,
                capture_output=True,
                text=True,
                timeout=5,
            )
            self.assertEqual(result.returncode, 1)
            self.assertEqual(len(capture.read_text(encoding="utf-8").splitlines()), 2)

    def test_requires_a_selector(self):
        result = subprocess.run(
            [str(UNDO_SCRIPT), "--force"],
            capture_output=True,
            text=True,
            timeout=5,
        )
        self.assertEqual(result.returncode, 2)
        self.assertIn("Select --steam", result.stderr)


if __name__ == "__main__":
    unittest.main()
