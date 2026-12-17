"""从原生帧与去字帧测量，不改写 PNG。"""
import argparse
import json
import numpy as np
from PIL import Image
from fontTools.ttLib import TTFont
from scan import ROOT


def lum(im):
    v = im.astype(float) / 255
    return np.where(v <= .04045, v / 12.92, ((v + .055) / 1.055) ** 2.4) @ [.2126, .7152, .0722]


def contrast(a, b):
    x, y = lum(a), lum(b)
    return (np.maximum(x, y) + .05) / (np.minimum(x, y) + .05)


def frame(name):
    im = Image.open(ROOT / (name + '.png'))
    assert im.size == (640, 360)
    return np.asarray(im.convert('RGB'))


def measure():
    data = json.loads((ROOT / 'frames.json').read_text(encoding='utf8'))
    cmap = TTFont('assets/fonts/chill-bitmap-16px-ui.ttf').getBestCmap()
    results = {}
    failures = []
    refs = {}
    for key, fields in data['frames'].items():
        if key.endswith(('_blank', '_desktop')):
            continue
        img, bg, pc = (frame(key + ext) for ext in ('', '_blank', '_desktop'))
        delta = np.any(img != bg, axis=2)
        changed = np.any(img != pc, axis=2)
        remaining = delta.copy()
        rows = []
        for x, y, w, h, advance, s, color in fields:
            region = np.s_[y:y+h, x:x+w]
            mask = delta[region]
            yy, xx = np.where(mask)
            assert xx.size and all(ord(c) in cmap for c in s), s
            assert advance <= w and x+w <= 640 and y+h <= 360, s
            remaining[region] = False
            ratios = contrast(img[region][mask], bg[region][mask])
            rows.append(dict(label=s, pixels=int(xx.size), minimum=float(ratios.min()),
                             maximum=float(ratios.max()), advance=advance,
                             margin=[int(xx.min()), int(w-1-xx.max()), int(yy.min()), int(h-1-yy.max())]))
            if ratios.min() < 4.5:
                failures.append([key, s, float(ratios.min())])
        assert not remaining.any()
        result = dict(rows=rows, touch_text=int((changed & delta).sum()),
                      touch_pixels=int(changed.sum()))
        if '_hud_' in key:
            ref = refs.setdefault(key.split('_')[-1], img[40:])
            assert np.array_equal(ref, img[40:])
            result['covered_centers'] = sum(int(changed[y, x]) for x, y in data['bullets'])
            for device, src in [('touch', img), ('pc', pc)]:
                core = src[268, 12:628]
                scores = np.minimum(contrast(core, src[266, 12:628]), contrast(core, src[270, 12:628]))
                bad = np.flatnonzero(scores < 3) + 12
                runs = np.split(bad, np.where(np.diff(bad) > 1)[0] + 1)
                result[device] = dict(failed_x=[[int(t[0]), int(t[-1])] for t in runs if t.size],
                                      passed=int((scores >= 3).sum()), minimum=float(scores.min()),
                                      median=float(np.median(scores)), maximum=float(scores.max()),
                                      under_touch=int(((scores < 3) & changed[268, 12:628]).sum()))
        results[key] = result
    output = dict(results=results, below_4_5=failures)
    (ROOT / 'metrics.json').write_text(json.dumps(output, ensure_ascii=False, indent=2), encoding='utf8')
    return output


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--compact', action='store_true')
    parser.add_argument('--only-failing', action='store_true')
    args = parser.parse_args()
    report = measure()
    if args.only_failing:
        print(report['below_4_5'])
    else:
        print('12 pairs measured, below 4.5:', len(report['below_4_5']))
        if not args.compact:
            for key, row in report['results'].items():
                if '_event_' in key:
                    print(key, round(min(r['minimum'] for r in row['rows']), 2))
