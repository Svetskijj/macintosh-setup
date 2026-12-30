import os, tempfile, unittest
from pathlib import Path
from frame_stats import read_frames, summarize, percentile
from backup_config import backup

class StatsTests(unittest.TestCase):
    def test_constant_frames(self):
        result=summarize([1000/60]*4)
        self.assertAlmostEqual(result['mean_fps'],60)
        self.assertEqual(result['over_budget_frames'],0)
    def test_stutter(self):
        result=summarize([10,10,10,50])
        self.assertEqual(result['max_frame_ms'],50)
        self.assertEqual(result['over_budget_frames'],1)
        self.assertEqual(result['over_budget_pct'],25)
    def test_percentile_interpolation(self):
        self.assertAlmostEqual(percentile([10,20],.95),19.5)
    def test_invalid_values(self):
        for x in [[],[0],[float('nan')],[-1]]:
            with self.assertRaises(ValueError): summarize(x)
    def test_csv_validation(self):
        with tempfile.TemporaryDirectory() as d:
            path=Path(d)/'data.csv'
            path.write_text('frame_ms\n16.6\n18.1\n')
            self.assertEqual(read_frames(path),[16.6,18.1])
            path.write_text('frame_ms\nNaN\n')
            with self.assertRaises(ValueError): read_frames(path)

class BackupTests(unittest.TestCase):
    def test_copy_and_refuse_overwrite(self):
        with tempfile.TemporaryDirectory() as d:
            src,dest=Path(d)/'config',Path(d)/'copy'
            src.write_bytes(b'SYNTHETIC')
            self.assertEqual(len(backup(src,dest)),64)
            self.assertEqual(dest.read_bytes(),b'SYNTHETIC')
            self.assertEqual(os.stat(dest).st_mode & 0o777,0o600)
            with self.assertRaises(FileExistsError): backup(src,dest)
    def test_refuse_symlink(self):
        with tempfile.TemporaryDirectory() as d:
            src,link=Path(d)/'a',Path(d)/'link'
            src.write_text('SYNTHETIC')
            link.symlink_to(src)
            with self.assertRaises(ValueError): backup(link,Path(d)/'copy')

if __name__=='__main__': unittest.main()
