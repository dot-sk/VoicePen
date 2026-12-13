"""Verify the completed private run without printing personal data."""
import json
import sys
import numpy as np
from bench import detector, durations, recordings, speech, work

if not __debug__:
    raise RuntimeError("Run without -O")

assert not len(speech(np.zeros(32000, np.float32)))
x = np.zeros(480*45, np.float32)
x[480*10:480*12] = .5
x[480*30:480*31] = .25
assert np.array_equal(speech(x), np.r_[x[480*3:480*19], x[480*23:480*38]])

expected = {(i,d) for i,a in recordings() for d in durations if d=='full' or len(a)>=d*16000}
for name, variants in [('main','ABCD'), ('newer','A'), ('trim','E')]:
    rows = list(map(json.loads, (work/(name+'.jsonl')).open()))
    assert len(rows) == len(expected)*len(variants)
    assert {(i,d,k) for i,d,k,*_ in rows} == {(i,d,k) for i,d in expected for k in variants}
print('Complete grid:', len(expected), 'prefixes per variant')

old = {i:(code,v) for i,d,k,t,code,v,*_ in map(json.loads,(work/'main.jsonl').open()) if k=='A' and d==2}
predict, close = detector(sys.argv[1])
for i,a in recordings():
    if i in old:
        code,v,*_ = predict(np.clip(a[:32000], -1, 1))
        assert (code,v) == old[i]
print('Exact two-second replays:', len(old))
close()
