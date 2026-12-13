"""Decode public commands only where RMS and Silero disagree."""
from collections import Counter
import re
from commands import words
from study import ptr, prepare, native, work, json

rows = list(map(json.loads,(work/'commands.jsonl').open()))
assert native.load_asr(b'.local/lid/ggml/en.gguf',0)
counts = Counter()
for i,(tag,x) in enumerate(words()):
    r = rows[i]
    assert tag==r['tag']
    current = bool(r['current'])
    gates = {'pair': r['clarity']['pair']>=.5,
             'peak': r['clarity']['peak']>=.5,
             'default': bool(r['clarity']['default'])}
    if all(v==current for v in gates.values()):
        continue
    y,trimmed,_ = prepare(x)
    test = trimmed if len(trimmed) else y
    text = native.asr(ptr(test.ctypes.data),len(test),3)
    assert text is not None
    match = re.findall('[a-z]+',text.decode().lower())==[tag]
    for key,gate in gates.items():
        if gate!=current:
            counts[key,'gained' if gate else 'lost',match]+=1
print(counts)
