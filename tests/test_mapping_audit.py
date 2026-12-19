"""Run with python -B -m unittest discover -s tests -p test_mapping_audit.py."""
import unittest

import numpy as np

from tools.mapping_audit import chart_metrics, fit, groups, nearest, regular_windows


def tap(t, lane, index, length=0):
    return [t, lane, length, "", index]


class AuditTest(unittest.TestCase):
    def test_intercept_is_not_drift(self):
        beats = np.arange(384)
        result = fit(beats, np.full(384, .037))
        self.assertEqual(result["offset_ms"], 37)
        self.assertEqual(result["drift_ms"], 0)

    def test_slope_keeps_sign_with_missing_beats(self):
        index = np.array([4, 5, 50, 190, 380])
        result = fit(index, .025 - index * .0003)
        self.assertEqual(result["period_error_ms"], -.3)
        self.assertEqual(result["drift_ms"], -114.9)
        self.assertEqual(result["residual_p95_ms"], 0)

    def test_signed_distance_and_empty_reference(self):
        self.assertEqual(nearest([2, 5], [1, 4, 8]).tolist(), [-1, -1, 3])
        self.assertTrue(np.isinf(nearest([], [0])[0]))

    def test_single_shift_affects_both_intervals(self):
        notes = [tap(4 + i * .25, i % 2, i) for i in range(4)]
        changed = [n.copy() for n in notes]
        changed[1][0] += .018
        case = dict(control=notes, notes=changed)
        self.assertAlmostEqual(next(regular_windows(case))[0], 36)
        changed[1][4] = 42
        self.assertFalse(list(regular_windows(case)))

    def test_chord_is_one_time_but_not_a_single_tap(self):
        notes = [tap(4 + i * .25, i % 2, i) for i in range(4)]
        changed = [*notes, tap(4.75, 0, 3)]
        self.assertEqual(len(groups(changed)), 4)
        self.assertFalse(list(regular_windows(dict(control=notes, notes=changed))))

    def test_identify_only_occupied_hand(self):
        notes = [tap(4, 0, 0, .5), tap(4.1, 1, 1), tap(4.3, 0, 2)]
        chart = dict(notes=notes, rhythm={}, repeat=True, ms=0, id="id", hash="hash")
        raw = dict(events=[4, 4.1, 4.3], anchors=[4, 6], duration=8)
        metrics = chart_metrics(chart, chart, raw)
        self.assertEqual(metrics["overlaps"], 1)
        self.assertEqual(metrics["min_free_ms"], -200)
        self.assertEqual(metrics["missed_tier0"], 1)
