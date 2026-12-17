"""固定两种语义色的色相，扫描向黑或白混合的最小幅度。"""
import argparse
import json
from pathlib import Path

ROOT = Path("reports/stage7-g2-readability")
ROOT.mkdir(parents=True, exist_ok=True)


def luminance(rgb):
    return sum(w * (v / 3294.6 if v <= 10 else ((v / 255 + .055) / 1.055) ** 2.4)
               for w, v in zip((.2126, .7152, .0722), rgb))


def ratio(a, b):
    x, y = sorted([luminance(a), luminance(b)])
    return (y + .05) / (x + .05)


def scan(args):
    rows = []
    for step in range(51):
        colors, ratios = [], []
        for bg, target in [('f1dfb9', 0), ('f5d6a4', 0), ('243249', 255)]:
            for base in ('16986e', 'e34a55'):
                rgb = bytes(round(v + (target - v) * step / 50) for v in bytes.fromhex(base))
                colors.append(rgb.hex())
                ratios.append(round(ratio(rgb, bytes.fromhex(bg)), 4))
        rows.append(dict(step=step, colors=colors, ratios=ratios,
                         failed=[i for i, r in enumerate(ratios) if r < 5]))
    chosen = next(row for row in rows if not row['failed'])
    (ROOT / 'scan.json').write_text(json.dumps(rows, indent=2))
    if args.only_failing:
        print('failed steps:', [r['step'] for r in rows if r['failed']])
    else:
        print('51 candidates, first safe', chosen['step'] if args.compact else chosen,
              'feasible', sum(not r['failed'] for r in rows))


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--compact', action='store_true')
    parser.add_argument('--only-failing', action='store_true')
    scan(parser.parse_args())
