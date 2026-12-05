"""Snapshot replay regression using disposable fixtures and real Python checks.

This proves completion-gate behavior, not a native build or application runtime.
"""
from __future__ import annotations

import copy
import unittest

import test_verification_evidence as fixtures
from harness import evidence


class EvidenceBindingPilotTests(unittest.TestCase):
    def setUp(self):
        self.fixture = fixtures.VerificationEvidenceTests()
        self.addCleanup(self.fixture.doCleanups)
        self.fixture.setUp()

    def test_previous_snapshot_execution_cannot_complete_current_snapshot(self):
        receipt, _, item = self.fixture.make_receipt("static")
        first = self.fixture.prove(receipt, item)
        self.assertEqual(first["status"], "PASSED")
        self.assertEqual(evidence.apply_run_completion_gate(receipt), [])
        self.assertTrue(receipt["completionReady"])
        previous = copy.deepcopy(receipt["result"]["verification"]["checks"][0])

        second = self.fixture.prove(receipt, self.fixture.item())
        self.assertEqual(second["status"], "PASSED")
        self.assertEqual(evidence.apply_run_completion_gate(receipt), [])
        self.assertTrue(receipt["completionReady"])
        self.assertEqual(receipt["completionLevel"], "static")
        result = receipt["result"]["verification"]
        current = copy.deepcopy(result["checks"][0])

        # Both executions are genuine and still have unchanged inputs and logs.
        # Only the saved execution's snapshot binding is stale.
        self.assertEqual(previous["runId"], current["runId"])
        self.assertNotEqual(previous["snapshotId"], current["snapshotId"])
        self.assertEqual(current["snapshotId"], receipt["verificationSnapshot"]["snapshotId"])
        self.assertEqual(result["snapshotId"], current["snapshotId"])
        self.assertEqual(previous["inputSource"], current["inputSource"])
        self.assertTrue(evidence._execution_artifacts_valid(previous))
        self.assertTrue(evidence._execution_inputs_current(previous, receipt))

        result["checks"][0] = previous
        blockers = evidence.apply_run_completion_gate(receipt)
        self.assertEqual(
            {blocker["code"] for blocker in blockers},
            {"RUN_VERIFICATION_INCOMPLETE"},
        )
        self.assertFalse(receipt["completionReady"])
        self.assertIsNone(receipt["completionLevel"])

        # Restoring the matching execution must restore legitimate completion.
        result["checks"][0] = current
        self.assertEqual(evidence.apply_run_completion_gate(receipt), [])
        self.assertTrue(receipt["completionReady"])
        self.assertEqual(receipt["completionLevel"], "static")
        self.assertIsNone(receipt["build"])
        self.assertIsNone(receipt["runtime"])


if __name__ == "__main__":
    unittest.main()
