import unittest

from common.session_cleanup import (
    MANAGED_GLOBAL_PREP_COMMAND,
    configure_flatpak_commands,
    configure_global_prep_commands,
    normalize_timeout,
    remove_app_session_cleanup,
)


class SessionCleanupConfigTests(unittest.TestCase):
    def test_builds_a_global_command_and_preserves_user_commands(self):
        commands = configure_global_prep_commands(
            [{"do": "custom-start", "undo": "custom-stop"}],
            enabled=True,
            force=True,
            timeout="3",
            flatpak=False,
        )
        self.assertEqual(commands, [
            {"do": "custom-start", "undo": "custom-stop"},
            {
                "do": MANAGED_GLOBAL_PREP_COMMAND,
                "undo": "sunshine-session-undo --all --keep-steam-client "
                "--include-heroic-runners --force --timeout 3",
                "elevated": False,
            },
        ])

    def test_force_can_be_disabled_and_timeout_changed(self):
        app = configure_global_prep_commands(
            [], enabled=True, force=False, timeout="1.5", flatpak=True,
        )[0]
        self.assertEqual(
            app["undo"],
            "flatpak-spawn --host sunshine-session-undo --all --keep-steam-client "
            "--include-heroic-runners --timeout 1.5",
        )

    def test_disabling_cleanup_removes_only_the_managed_global_command(self):
        commands = configure_global_prep_commands(
            [{"do": MANAGED_GLOBAL_PREP_COMMAND}, {"do": "custom-start"}],
            enabled=False,
            force=True,
            timeout="3",
            flatpak=False,
        )
        self.assertEqual(commands, [{"do": "custom-start"}])

    def test_removes_only_old_per_application_cleanup_commands(self):
        app = {
            "prep-cmd": [
                {"do": "sunshine-session-do --steam"},
                {"do": "custom-start", "undo": "custom-stop"},
            ],
        }
        remove_app_session_cleanup(app)
        self.assertEqual(app["prep-cmd"], [{"do": "custom-start", "undo": "custom-stop"}])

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
