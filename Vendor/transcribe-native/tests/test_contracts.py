import json
from pathlib import Path
import sys
import unittest
import numpy as np
sys.path.insert(0, str(Path(__file__).resolve().parents[1]/'tools'))
from parity import compare, window_plan, validate_policy

class ParityTests(unittest.TestCase):
    def test_gates_fail_nonfinite_shape_and_local_error(self):
        self.assertTrue(compare(np.ones(8),np.ones(8),'block', 'F32')['pass'])
        for a,b in [(np.full(8,np.nan),np.ones(8)),(np.ones(7),np.ones(8)),(np.zeros(8),np.ones(8))]:
            self.assertFalse(compare(a,b,'block','F32')['pass'])
        self.assertTrue(compare(np.zeros(8),np.zeros(8),'block','F32')['pass'])
        self.assertFalse(compare(np.full(8,2e-6),np.zeros(8),'block','F32')['pass'])

    def test_frontend_elementwise_gate(self):
        self.assertFalse(compare(np.array([1.,0.001]),np.array([1.,0.]),'mel','F32')['pass'])

    def test_window_boundaries_and_exact_coverage(self):
        for frames in [1,624,625,626,627,1050,1051,2029,10000]:
            windows=window_plan(frames)
            coverage=[]
            for w in windows:
                a,b,ws,we=w
                self.assertLessEqual(we-ws,625)
                self.assertEqual(ws % 2, 0)
                self.assertLessEqual(a-ws,51)
                self.assertLessEqual(we-b,50)
                coverage.extend(range(a,b))
            self.assertEqual(coverage,list(range(frames)))
        self.assertEqual(len(window_plan(625)),1)
        self.assertEqual(len(window_plan(626)),2)

    def test_policy_mismatch_is_rejected(self):
        validate_policy('zapformer25-v1','zapformer25-v1')
        with self.assertRaises(ValueError): validate_policy('whole-input-diagnostic','zapformer25-v1')

if __name__=='__main__': unittest.main()
