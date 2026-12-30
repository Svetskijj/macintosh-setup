#!/usr/bin/env python3
"""Summarize a CSV with a frame_ms column; no game access or network."""
import argparse, csv, json, math, statistics
from pathlib import Path

def read_frames(path):
    with open(path, newline='', encoding='utf-8-sig') as file:
        reader = csv.DictReader(file)
        if not reader.fieldnames or 'frame_ms' not in reader.fieldnames:
            raise ValueError('CSV requires a frame_ms header')
        samples=[]
        for row in reader:
            try: value=float(row['frame_ms'])
            except (TypeError, ValueError): raise ValueError(f'line {reader.line_num}: invalid frame_ms') from None
            if value <= 0 or not math.isfinite(value):
                raise ValueError(f'line {reader.line_num}: frame_ms must be positive and finite')
            samples.append(value)
        return samples

def percentile(values, p):
    vals=sorted(values)
    index=(len(vals)-1)*p
    low=int(index)
    return vals[low] if low==len(vals)-1 else vals[low]+(vals[low+1]-vals[low])*(index-low)

def summarize(frames, target_fps=60.0):
    if not frames or not math.isfinite(target_fps) or target_fps<=0:
        raise ValueError('nonempty sample and a positive finite target required')
    if any(v<=0 or not math.isfinite(v) for v in frames):
        raise ValueError('all frames must be positive and finite')
    mean=statistics.fmean(frames)
    budget=1000.0/target_fps
    return {
        'samples':len(frames), 'duration_s':round(sum(frames)/1000.0,4),
        'mean_fps':round(1000/mean,3), 'mean_frame_ms':round(mean,3),
        'p95_frame_ms':round(percentile(frames,.95),3),
        'p99_frame_ms':round(percentile(frames,.99),3),
        'max_frame_ms':round(max(frames),3), 'target_fps':target_fps,
        'over_budget_frames':sum(v>budget*(1+1e-9) for v in frames),
        'over_budget_pct':round(100*sum(v>budget*(1+1e-9) for v in frames)/len(frames),3),
    }

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('csv',type=Path)
    parser.add_argument('--target-fps',type=float,default=60.0)
    args=parser.parse_args()
    try: print(json.dumps(summarize(read_frames(args.csv), args.target_fps),indent=2))
    except (OSError,ValueError) as err: parser.error(str(err))

if __name__=='__main__': main()
