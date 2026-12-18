import contextlib
import importlib.util
import io
import os
from pathlib import Path
import subprocess
import sys
import unittest


ROOT = Path(__file__).resolve().parents[1]


def run_calculator(name: str, variant: str = "12") -> subprocess.CompletedProcess:
    env = os.environ.copy()
    env["LAB_VARIANT"] = variant
    return subprocess.run(
        [sys.executable, str(ROOT / "labs" / name)],
        env=env,
        text=True,
        capture_output=True,
        check=False,
    )


class CalculatorTests(unittest.TestCase):
    def test_ipv4_calculations(self):
        result = run_calculator("lab08.py")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("215.12.128.0/19", result.stdout)
        self.assertIn("185.12.251.0/24", result.stdout)
        self.assertIn("mask=255.255.240.0", result.stdout)
        self.assertIn("smallest common prefix: /13", result.stdout)

    def test_ipv6_and_eui64_calculations(self):
        result = run_calculator("lab11.py")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("2001:db8:acad::/48", result.stdout)
        self.assertIn("268435456 subnets with /92", result.stdout)
        self.assertIn("1090:2BFF:FEE2:610C", result.stdout)
        # The input side must show the substituted variant, not the source
        # template placeholder. This catches a calculator that only calculates
        # correctly internally while printing an unusable report.
        self.assertNotIn("[N]", result.stdout)
        self.assertIn("FF80:0000:0000:0000:0123:1234:ABCD:1212", result.stdout)

    def test_all_record_book_variants(self):
        for variant in range(100):
            with self.subTest(variant=variant):
                ipv4 = run_calculator("lab08.py", f"{variant:02d}")
                self.assertEqual(ipv4.returncode, 0, ipv4.stderr)
                ipv6 = run_calculator("lab11.py", f"{variant:02d}")
                self.assertEqual(ipv6.returncode, 0, ipv6.stderr)
                self.assertNotIn("[N]", ipv6.stdout)

    def test_known_eui64_vector(self):
        spec = importlib.util.spec_from_file_location("lab11", ROOT / "labs" / "lab11.py")
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            module.eui64("0011.2233.4455", 12)
        self.assertIn("EUI-64:      0211:22FF:FE33:4455", output.getvalue())

    def test_invalid_variant_is_rejected(self):
        result = run_calculator("lab08.py", "123")
        self.assertEqual(result.returncode, 2)
        self.assertIn("LAB_VARIANT", result.stderr)


if __name__ == "__main__":
    unittest.main()
