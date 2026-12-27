"""Offline checks for the downlink example's Python analysis tools."""

import unittest
from contextlib import redirect_stdout
from io import StringIO
from pathlib import Path
from tempfile import TemporaryDirectory

import numpy as np

from downlink_stats import estimates
from screen_integral import C, alpha, compare, fresnel, integrate, pupil, spectrum, weak


class DownlinkTest(unittest.TestCase):
    def test_cluster_influence(self):
        # Nonconstant within-draw power, with identical receivers so the
        # paired pupil ratios have exactly zero sampling uncertainty.
        rows = np.array([[1, 1.5], [2, 5], [3, 10]], dtype=float)
        data = np.repeat(rows[:, None, :], 10, axis=1)
        _, value, influence = estimates(data)
        self.assertAlmostEqual(np.exp(value["SI"][0]), 5.5 / 4 - 1)
        for key in ["A", "annular/clear"]:
            np.testing.assert_array_equal(value[key], 0)
            np.testing.assert_array_equal(influence[key], 0)
        for i in range(len(data)):
            step = 1e-6
            mean, second = rows.mean(axis=0) + step * (rows[i] - rows.mean(axis=0))
            shifted = np.log(second / mean**2 - 1)
            self.assertAlmostEqual(
                (shifted - value["SI"][0]) / step, influence["SI"][i, 0], places=5
            )

    def test_coincident_screens(self):
        with TemporaryDirectory() as directory:
            table = Path(directory) / "test.npz"
            info = Path(directory) / "path.info"
            q = np.geomspace(0.001, 100, 256)
            R = np.array([0.1, 10.0])
            first = R[:, None] * np.exp(-q) * q
            np.savez(table, q=q, R=R, first=first, rest=first)

            def evaluate(layers):
                info.write_text(f"1.55e-6 {layers} [(0.2, 0.3)]")
                out = StringIO()
                with redirect_stdout(out):
                    compare(table, info)
                return np.loadtxt(StringIO(out.getvalue()), skiprows=2)

            np.testing.assert_allclose(
                evaluate([(10000.0, 1e-12)]),
                evaluate([(10000.0, 3e-13), (10000.0, 7e-13)]),
            )
            with self.assertRaises(ValueError):
                evaluate([(10000.0, 1e-9)])

    def test_screen_limits(self):
        q, first, rest = spectrum([0.1, 4, 1000])
        linear = C * q ** (-alpha) * (1 - fresnel(q)) / weak
        self.assertAlmostEqual(integrate(q, linear), 1, delta=1e-4)
        si = integrate(q, first + rest)
        self.assertTrue(np.all(integrate(q, rest) > 0))
        self.assertAlmostEqual(si[0], 0.1, delta=0.001)
        self.assertAlmostEqual(si[-1], 1 + 0.476 * (1000 / weak) ** (-0.4), delta=0.003)
        # Independent, doubled q grid and higher angular/radial orders.
        self.assertAlmostEqual(si[1], 1.49704, delta=0.0001)
        d = 0.2 * np.sqrt(2 * np.pi / 1.55e-6 / (4 * 1140.23656))
        self.assertAlmostEqual(
            integrate(q, (first[1] + rest[1]) * pupil(q * d, 0.3)), 0.045195, delta=1e-5
        )


if __name__ == "__main__":
    unittest.main()
