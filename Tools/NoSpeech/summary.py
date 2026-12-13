"""Summarize experiments without outputting individual samples."""
import json
from pathlib import Path
from collections import Counter
import numpy as np

work = Path('.local/no-speech')


def rows(group):
    return [json.loads(line) for line in (work/f'{group}.jsonl').read_text().splitlines()]


def decisions(r):
    v = r['clarity']
    pair = v['pair']
    current = bool(r['current'])
    default = bool(v['default'])
    return (current, r['tg'], r['adaptive'], r['raw']['default'], default, current and default,
            pair>=.5, v['peak']>=.5, current and v['peak']>=.5,
            v['peak']>=.5 if r['duration']<=2 else default,
            current and v['peak']>=.1, current or default)


def summary(name,a):
    print(name,len(a),*np.sum([decisions(r) for r in a],axis=0),
          'ms',*np.percentile([r['clarity']['ms'] for r in a],[50,95]).round(2))


if __name__=='__main__':
    if not __debug__:
        raise RuntimeError('Run without -O')
    expected = {'commands': 8000, 'esc': 120, 'rn_esc': 120, 'loudest': 120, 'synthetic': 201}
    print('group n current tg adaptive raw-default default current&default pair50 peak50 current&peak50 short50/longDefault current&peak10 current|default')
    for group in ['original','short','mix','quiet','commands','esc','loudest','synthetic','delayed','rn_original','rn_short','rn_mix','rn_esc']:
        a=rows(group)
        assert a and len(a) == expected.get(group, len(a)), group
        assert all(i == r['i'] for i, r in enumerate(a)), group
        summary(group,a)
        if group in ('esc','synthetic','delayed','commands'):
            for tag in sorted(set(r['tag'] for r in a)):
                summary(' '+tag,[r for r in a if r['tag']==tag])
        if group in ('mix','rn_mix'):
            for db in ('15','5'):
                summary(' snr'+db,[r for r in a if r['tag'].rstrip('0123456789')+db==r['tag']])
    held = rows('holdout')
    print('holdout n, RMS, default, pair50, peak50, ms', len(held), sum(r['current'] for r in held),
          sum(r['clarity']['default'] for r in held),sum(r['clarity']['pair']>=.5 for r in held),
          sum(r['clarity']['peak']>=.5 for r in held),np.percentile([r['clarity']['ms'] for r in held],[50,95]))
    for prefix in ['','rn_']:
        clean=rows('esc')
        gates=rows(prefix+'esc')
        for kind in ([0,1,2,3] if not prefix else [0,2,3]):
            output=rows(prefix+'asr'+str(kind))
            assert len(gates)==len(output)==len(clean)==120
            for index, ((i, tag, code), gate, original) in enumerate(zip(output, gates, clean)):
                assert index == i == gate['i'] == original['i']
                assert tag == gate['tag'] == original['tag']
                assert code in (0, 1, 2, 3) if gate['current'] else code == -1
            passed=[i for i,_,code in output if code==3]
            print(prefix,kind,'codes',dict(Counter(r[2] for r in output)),
                  'after default, peak50, pre-RN default, pre-RN peak50',
                  sum(gates[i]['clarity']['default'] for i in passed),
                  sum(gates[i]['clarity']['peak']>=.5 for i in passed),
                  sum(clean[i]['clarity']['default'] for i in passed),
                  sum(clean[i]['clarity']['peak']>=.5 for i in passed))
    for group in ('commands', 'short', 'esc'):
        peaks = np.array([r['clarity']['peak'] for r in rows(group)])
        print(group, 'peak sensitivity', {t: int(sum(peaks >= t)) for t in (.25, .5, .75)})
