import os
from pathlib import Path
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]


class PrefixDelegationHookTests(unittest.TestCase):
    def test_derives_and_configures_downstream_prefix(self):
        with tempfile.TemporaryDirectory() as directory:
            work = Path(directory)
            ip_log = work / "ip.log"
            fake_ip = work / "ip"
            fake_ip.write_text(
                "#!/bin/sh\nprintf '%s\\n' \"$*\" >> \"$IP_LOG\"\n"
            )
            fake_ip.chmod(0o755)
            env = os.environ.copy()
            env.update(
                {
                    "PATH": f"{work}{os.pathsep}{env['PATH']}",
                    "IP_LOG": str(ip_log),
                    "LAB_DHCLIENT_LOG": str(work / "client.log"),
                    "LAB_DNS_FILE": str(work / "dns.conf"),
                    "reason": "BOUND6",
                    "interface": "wan0",
                    "new_ip6_prefix": "2001:db8:1234::/48",
                    "LAB_PD_INTERFACE": "lan0",
                    "LAB_PD_SLA_ID": "1",
                    "LAB_PD_SLA_LEN": "16",
                    "LAB_PD_IFID": "1",
                }
            )
            result = subprocess.run(
                ["sh", str(ROOT / "lib" / "dhclient-script.sh")],
                env=env,
                text=True,
                capture_output=True,
                check=False,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            commands = ip_log.read_text()
            self.assertIn(
                "-6 address replace 2001:db8:1234:1::1/64 dev lan0", commands
            )
            self.assertIn(
                "-6 route replace 2001:db8:1234:1::/64 dev lan0", commands
            )
            self.assertIn("derived=2001:db8:1234:1::/64", result.stdout)


if __name__ == "__main__":
    unittest.main()
