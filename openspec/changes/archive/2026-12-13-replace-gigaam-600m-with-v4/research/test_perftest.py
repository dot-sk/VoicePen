import json
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

import perftest as bench


class BenchmarkTests(unittest.TestCase):
    def setUp(self):
        self.rows = [dict(actual_backend='MTL0')] + [
            dict(repeat=i, status=0, sample_count=100, text='Пример.', native_wall_s=0.1,
                 model_load_s=1, peak_rss_bytes=1024, mel_ms=1, encode_ms=90, decode_ms=5)
            for i in range(3)
        ]

    def parse(self, rows):
        return bench.parse_log('\n'.join(map(json.dumps, rows)), 100)

    def test_complete_run(self):
        self.assertEqual(self.parse(self.rows), ('MTL0', self.rows[1:]))

    def test_bad_evidence(self):
        for field, value in [('repeat', 0), ('status', 1), ('sample_count', 99),
                             ('text', 'Другое'), ('native_wall_s', float('nan'))]:
            with self.subTest(field=field), self.assertRaises(ValueError):
                self.parse(self.rows[:-1] + [dict(self.rows[-1], **{field: value})])
        for rows in [self.rows[:-1], [dict(actual_backend='CPU')] + self.rows[1:]]:
            with self.assertRaises(ValueError):
                self.parse(rows)

    def test_wrong_model(self):
        with TemporaryDirectory() as tmp:
            model = Path(tmp) / 'v4-Q8_0.gguf'
            model.write_bytes(b'wrong weights')
            with self.assertRaisesRegex(ValueError, 'model digest'):
                bench.verify_model('Q8_0', model)

    def test_snapshot_identity_coverage_and_audio(self):
        with TemporaryDirectory() as tmp:
            folder = Path(tmp)
            audio = folder / 'sample.wav'
            bench.sf.write(audio, bench.np.zeros(16000), 16000)
            entry = dict(id='sample', sha256=bench.sha256(audio), duration=1,
                         audio=audio.name, reference='пример')
            snapshot = folder / 'dataset.json'
            snapshot.write_text(json.dumps(dict(entries=[entry])))
            digest = bench.sha256(snapshot)
            self.assertEqual(bench.verified_entries(snapshot, digest, 1), [entry])
            with self.assertRaisesRegex(ValueError, 'Incomplete'):
                bench.verified_entries(snapshot, digest, 27)
            with self.assertRaisesRegex(ValueError, 'snapshot digest'):
                bench.verified_entries(snapshot, '0' * 64, 1)
            audio.write_bytes(b'changed')
            with self.assertRaisesRegex(ValueError, 'audio digest'):
                bench.verified_entries(snapshot, digest, 1)

    def test_frozen_scoring(self):
        norms = bench.frozen_norms(json.loads((bench.ROOT / 'Vendor/transcribe-native/pins.json').read_text()))
        self.assertEqual(len(norms), 4)
        rows = [dict(scores={key: bench.evaluate.edit_metrics(ref, hyp, norm)
                             for key, norm in norms.items()})
                for ref, hyp in [('один два', 'один'), ('три', 'три')]]
        self.assertAlmostEqual(bench.metrics(rows, norms)['base']['wer'], 1/3)


if __name__ == '__main__':
    unittest.main()
