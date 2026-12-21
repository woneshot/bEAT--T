"""Run with python -B -m unittest discover -s tests -p test_mapping_audit.py."""
import unittest

import numpy as np

from tools.mapping_audit import BEATS, chart_metrics, fit, groups, nearest, pulse_errors, regular_windows


def tap(t, lane, index, length=0):
    return [t, lane, length, "", index]


class AuditTest(unittest.TestCase):
    def test_decoded_delay_is_not_subtracted_twice(self):
        pulse = dict(offset_ms=25.1, drift_ms=0, residual_p95_ms=.01, matches=BEATS)
        chart = dict(pulse, total=BEATS - 4, matches=BEATS - 4)
        case = dict(pcm=pulse, grid=pulse.copy(), chart=chart)
        self.assertEqual(pulse_errors(case), [])
        chart["offset_ms"] = 0
        self.assertEqual(pulse_errors(case), ["chart phase vs PCM"])

    def test_pulse_regressions_are_independent(self):
        pulse = dict(offset_ms=0, drift_ms=0, residual_p95_ms=.01, matches=BEATS)
        chart = dict(pulse, total=BEATS - 7, matches=BEATS - 7)
        case = dict(pcm=pulse, grid=dict(pulse, drift_ms=-12), chart=chart)
        self.assertEqual(pulse_errors(case), ["grid drift vs PCM", "pulse chart coverage or jitter"])
        chart.update(matches=BEATS - 6, total=BEATS - 6, drift_ms=-5)
        self.assertEqual(pulse_errors(case), ["grid drift vs PCM", "chart drift vs PCM"])

    def test_pickup_is_checked_independently(self):
        pulse = dict(offset_ms=0, drift_ms=0, residual_p95_ms=.01, matches=BEATS, total=BEATS)
        case = dict(pcm=pulse, grid=pulse, chart=pulse, pickup_error_ms=3.7)
        self.assertEqual(pulse_errors(case), [])
        case["pickup_error_ms"] = 236
        self.assertEqual(pulse_errors(case), ["missing or shifted pickup"])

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

    def test_only_accounted_repairs_can_change_group_count(self):
        notes = [tap(4 + i * .25, i % 2, i) for i in range(6)]
        case = dict(control=notes, notes=notes[:1] + [tap(4.125, 1, 7)] + notes[1:])
        with self.assertRaises(ValueError):
            list(regular_windows(case))
        case["restored"] = [1]
        with self.assertRaises(ValueError):
            list(regular_windows(case))
        case["rhythm"] = {"repair": {"restored": 1}}
        self.assertEqual(len(list(regular_windows(case))), 2)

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
