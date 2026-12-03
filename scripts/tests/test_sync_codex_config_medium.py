"""Medium tests for syncing Codex settings to an existing installation."""

from pathlib import Path
import subprocess
import sys
import tempfile
import tomllib
import unittest


SYNC_SCRIPT = Path(__file__).resolve().parents[1] / "sync-codex-config.py"


class TestSyncCodexConfig(unittest.TestCase):
    def test_sync_to_workspace_write_retires_workspace_dev_and_keeps_personal_profiles(self):
        with tempfile.TemporaryDirectory() as directory:
            # Arrange: Start with the old default and a separate personal profile.
            source = Path(directory) / "source.toml"
            installed = Path(directory) / "config.toml"
            source.write_text(
                'sandbox_mode = "workspace-write"\n'
                '[sandbox_workspace_write]\n'
                'network_access = true\n'
            )
            installed.write_text(
                'default_permissions = "workspace-dev"\n'
                '[permissions.workspace-dev]\n'
                'extends = ":workspace"\n'
                '[permissions.personal]\n'
                'extends = ":read-only"\n'
            )

            # Act: Sync the new sandbox configuration over the existing installation.
            subprocess.run(
                [sys.executable, SYNC_SCRIPT, "--source", source, "--dest", installed],
                check=True, stdout=subprocess.PIPE,
            )

            # Assert: Only the retired settings disappear during the migration.
            config = tomllib.loads(installed.read_text())
            self.assertNotIn("default_permissions", config)
            self.assertEqual(config["permissions"], {"personal": {"extends": ":read-only"}})
            self.assertEqual(config["sandbox_mode"], "workspace-write")
            self.assertIs(config["sandbox_workspace_write"]["network_access"], True)
