import unittest

from common.session_cleanup import (
    configure_flatpak_commands,
    configure_session_cleanup,
    normalize_timeout,
)


class SessionCleanupConfigTests(unittest.TestCase):
    def test_builds_source_specific_commands(self):
        cases = {
            "steam": (
                "sunshine-session-do --steam",
                "sunshine-session-undo --steam --keep-steam-client --force --timeout 3",
            ),
            "heroic": (
                "sunshine-session-do --heroic",
                "sunshine-session-undo --heroic --include-heroic-runners --force --timeout 3",
            ),
            "all": (
                "sunshine-session-do --all",
                "sunshine-session-undo --all --keep-steam-client "
                "--include-heroic-runners --force --timeout 3",
            ),
        }
        for source, expected in cases.items():
            with self.subTest(source=source):
                app = {"name": "Game", "_cleanup-source": source}
                configure_session_cleanup(app)
                self.assertNotIn("_cleanup-source", app)
                self.assertEqual(app["prep-cmd"][0]["do"], expected[0])
                self.assertEqual(app["prep-cmd"][0]["undo"], expected[1])

    def test_cleanup_can_be_disabled_without_leaking_private_field(self):
        app = {"name": "Game", "_cleanup-source": "steam"}
        configure_session_cleanup(app, enabled=False)
        self.assertEqual(app, {"name": "Game"})

    def test_force_can_be_disabled_and_timeout_changed(self):
        app = {"_cleanup-source": "steam"}
        configure_session_cleanup(app, force=False, timeout="1.5")
        self.assertEqual(
            app["prep-cmd"][0]["undo"],
            "sunshine-session-undo --steam --keep-steam-client --timeout 1.5",
        )

    def test_rejects_unsafe_timeout(self):
        for value in ("", "-1", "3; reboot", "abc"):
            with self.subTest(value=value), self.assertRaises(ValueError):
                normalize_timeout(value)

    def test_flatpak_wraps_launch_and_lifecycle_commands(self):
        app = {
            "cmd": "game",
            "detached": ["launcher"],
            "working-dir": "/home/test",
            "prep-cmd": [{"do": "session-do", "undo": "session-undo"}],
        }
        configure_flatpak_commands(app)
        self.assertEqual(app["working-dir"], "/")
        self.assertEqual(app["cmd"], "flatpak-spawn --host game")
        self.assertEqual(app["detached"], ["flatpak-spawn --host launcher"])
        self.assertEqual(app["prep-cmd"], [{
            "do": "flatpak-spawn --host session-do",
            "undo": "flatpak-spawn --host session-undo",
        }])


if __name__ == "__main__":
    unittest.main()
