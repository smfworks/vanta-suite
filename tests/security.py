"""Offline installer and credential boundary regressions."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class Security(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        self.env = dict(HOME=temp.name, PATH=temp.name + ":" + os.environ["PATH"])

    def script(self, name, body):
        path = self.home / name
        path.write_text("#!/bin/sh\nset -eu\n" + body)
        path.chmod(0o700)
        return path

    def invoke(self, *args, **env):
        return subprocess.run(args, env={**self.env, **env}, capture_output=True, text=True)

    def test_linux_guard(self):
        suite = self.home / "suite"
        shutil.copytree(ROOT / "installers/linux-systemd", suite)
        self.script("suite/install-guard.sh", 'echo "$@" > "$HOME/args"')
        self.script("systemctl", 'exit "$SYSTEMD_STATUS"')
        self.script("curl", 'while [ "$1" != -o ]; do shift; done; cp "$HOME/archive" "$2"')
        self.script("vanta-desk", "exit 0")
        subprocess.run(["tar", "czf", "archive", "vanta-desk"], cwd=self.home, check=True)
        manifest = json.loads((ROOT / "suite.manifest.json").read_text())
        for asset in manifest["components"]["vanta-desk"]["assets"].values():
            asset["sha256"] = hashlib.sha256((self.home / "archive").read_bytes()).hexdigest()
        pin = self.home / "manifest"
        pin.write_text(json.dumps(manifest))
        log = self.home / "args"
        for status, flags, expected in [
            ("0", ["--no-start"], "--no-start"),
            ("0", ["--skip-verify"], "--skip-verify"),
            ("1", [], "--no-start"),
            ("1", ["--skip-guard"], None),
        ]:
            log.unlink(missing_ok=True)
            result = self.invoke(suite / "install-suite.sh", "--manifest", pin, *flags,
                                 SYSTEMD_STATUS=status)
            self.assertEqual(result.returncode, 0, result.stderr)
            if expected:
                self.assertEqual(log.read_text().split(), ["--manifest", str(pin), expected])
            else:
                self.assertFalse(log.exists())

    def test_prime_wrapper(self):
        template = (ROOT / "installers/macos-launchd/run-vanta-prime.sh").read_text()
        node = self.script("node", 'echo "${VANTA_GUARD_TOKEN:-optional}"')
        wrapper = self.home / "run"
        token = self.home / ".config/vanta-guard/guard.env"
        token.parent.mkdir(parents=True)
        for required, value, code in [(1, None, 1), (1, "", 1), (1, " ", 1),
                                      (1, "fixture", 0), (0, None, 0)]:
            wrapper.write_text(template.replace("__NODE__", str(node))
                               .replace("__GUARD_REQUIRED__", str(required)))
            token.unlink(missing_ok=True)
            if value is not None:
                token.write_text("VANTA_GUARD_TOKEN=" + value)
            result = self.invoke("sh", wrapper, VANTA_GUARD_TOKEN="inherited")
            self.assertEqual(result.returncode, code, result.stderr)
            self.assertEqual(result.stdout.strip(), "" if code else value or "optional")

    def test_stack_destinations(self):
        verify = ROOT / "addons/scripts/verify-stack.sh"
        log = self.home / "calls"
        self.script("curl", '''echo "$*" >> "$HOME/calls"
case "$*" in *"@-"*) cat >/dev/null ;; esac
echo '{}'
''')
        token = self.home / "token"
        token.write_text("fixture")
        self.env.update(VANTA_PRIME_TOKEN_FILE=str(token), VANTA_GUARD_TOKEN="fixture",
                        VANTA_DESK_GATEWAY_TOKEN="fixture")
        for component in ("DESK", "PRIME", "GUARD"):
            for host in ("192.0.2.1", "127.0.0.1@192.0.2.1", "127.0.0.1:65536",
                         "127.0.0.1/redirect", "{127.0.0.1,192.0.2.1}"):
                result = self.invoke(verify, **{f"VANTA_{component}_URL": "http://" + host})
                self.assertEqual(result.returncode, 2)
                self.assertFalse(log.exists())
        result = self.invoke(verify, VANTA_DESK_URL="http://[::1]:18790")
        self.assertEqual(result.returncode, 1)  # Empty JSON fixtures fail health checks.
        calls = log.read_text().splitlines()
        self.assertEqual(len(calls), 9)
        for call in calls:
            self.assertTrue(call.startswith("-q --noproxy * --globoff "))
            self.assertNotIn("fixture", call)


if __name__ == "__main__":
    unittest.main()
