"""Aggregate only. No paths, transcript text, or individual identifiers in output."""
from collections import Counter
import json
import re
import sqlite3
import zlib

import numpy as np
from bench import work, durations, recordings, support

sample = json.loads((work/'sample.json').read_text())
labels = {i:r['label'] for i,r in enumerate(sample)}
whisper = {(i,d):(code,p,ms) for i,d,code,p,ms in map(json.loads,(work/'whisper.jsonl').open())}
matched = {i for i in labels if whisper[i,'full'][0]==labels[i] and whisper[i,'full'][1]>=.8}
print('Whisper agreement',Counter(labels[i] for i in matched))
groups = {'mixed':{i for i,r in enumerate(sample) if r['mixed']},'tech':set(),'quiet':set(),'pause':set(),'short':set()}
technical = re.compile(r'\b(?:api|git\w*|codex|swift\w*|endpoint|backend|frontend|rebase|master|main|pipeline|whisper|nemotron|gigaam|voicepen|coreml|ios|macos|rnnoise|openai|docker|jira|pr|mr|llm|asr|sql|postgres\w*|model|json|yaml|web|ui|sdk|cli|http\w*|mcp|telegram|github|javascript|typescript|python|rust|react|node|npm)\b',re.I)
for row in json.load(open('.local/asr-quality/archive27/archive.json'))['entries']:
    for i,r in enumerate(sample):
        if r['source']=='archive' and r['path'].endswith('/'+row['audio']) and technical.search(row['reference']):
            groups['tech'].add(i)
for name in ['VoicePen','VoicePen Dev']:
    db = sqlite3.connect((support/name/'VoicePen.sqlite').as_uri()+'?mode=ro', uri=True)
    ids = {r['path']:i for i,r in enumerate(sample) if r['source']==name and r['mixed']}
    for path,t,b,f in db.execute("SELECT url,raw_text,raw_text_compressed,text_storage_format FROM voice_history JOIN archived_audio_links ON owner_id=id WHERE owner_kind='voice_history'"):
        if path in ids and technical.search(zlib.decompress(b).decode() if f=='zlib' else t):
            groups['tech'].add(ids[path])
    if name=='VoicePen':
        prev = None
        delays = {}
        for m,t in db.execute("""SELECT json_extract(model_metadata_json,'$.modelId'),json_extract(timings_json,'$.modelReadiness')
             FROM voice_history WHERE status='insertAttempted' ORDER BY created_at"""):
            if t is not None and m!=prev:
                delays.setdefault(m,[]).append(t*1000)
            prev = m
        print('historical switches',[(m,len(v),round(np.median(v),2)) for m,v in delays.items()])
for i,x in recordings():
    if len(x)<48000:
        groups['short'].add(i)
    if np.mean(x*x)<1e-4:
        groups['quiet'].add(i)
    loud = np.flatnonzero(np.mean(x[:len(x)//480*480].reshape(-1,480)**2,axis=1)>0.008**2)
    if np.any(np.diff(loud)>34):
        groups['pause'].add(i)


def route(row, minimum=None):
    s,code,p = row[:3]
    if minimum is None:
        minimum = 2 if s<1 else .85 if s<2 else .75 if s<5 else .6 if s<10 else .5
    return code if p>=minimum and code in ('ru','en') else '?'


def stats(rows, minimum=None):
    matrix = Counter((labels[i],route(row,minimum)) for i,row in rows.items())
    hits = [matrix[l,l] for l in ['ru','en']]
    totals = [sum(labels[i]==l for i in rows) for l in ['ru','en']]
    wrong = [matrix['ru','en'],matrix['en','ru']]
    return hits,totals,len(rows)-sum(hits)-sum(wrong),wrong


def show(key, rows, minimum=None):
    if not rows:
        return
    hits,n,f,w = stats(rows,minimum)
    ms = [r[3] for r in rows.values() if r[3]]
    raw = [sum(labels[i]==r[1]==l for i,r in rows.items()) for l in ['ru','en']]
    print(key,'top',*raw,'hit',*hits,'of',*n,'fallback',f,'wrong',*w,'ms',np.round(np.percentile(ms,[50,95]),1) if ms else '-')


for name in ['newer','trim','main']:
    data = {}
    for i,d,k,*row in map(json.loads,(work/(name+'.jsonl')).open()):
        data.setdefault((k,d),{})[i] = row
    print(name)
    for k in sorted({k for k,d in data}):
        full = data[k,'full']
        assert len(full)==len(labels), 'incomplete run'
        for d in durations:
            rows = data[k,d]
            if k=='A' or d in [1,2,3,5,'full']:
                show((k,d),rows)
            if k=='A' and name=='main':
                show('final',rows,.6)
                print('cpu',round(np.median([r[4] for r in rows.values()]),2))
        show('matched', {i:full[i] for i in matched})
        show('final',full,.6)
        for group,ids in groups.items():
            show(group,{i:full[i] for i in ids})
        if k!='A' or name!='main':
            continue
        for d in [1,2,3,'full']:
            rows=data[k,d]
            print('matrix',d,Counter((labels[i],route(r)) for i,r in rows.items()))
            for threshold in [.8,.9,.95]:
                show(threshold,rows,threshold)
            for tag in ['asr','release']:
                ratios=[r[3]/sample[i][tag]/10 for i,r in rows.items() if sample[i][tag]]
                print(tag,len(ratios),round(np.median(ratios),1))
            for group in ['mixed','tech']:
                show(group,{i:r for i,r in rows.items() if i in groups[group]})
        for ds in [durations,[1,2,5,10,'full'],[2,3,5,'full']]:
            first = {}
            for d in ds:
                for i,r in data[k,d].items():
                    if route(r)!='?' and i not in first:
                        first[i]=r
            show('first',first)
            print('first correct p50/p95 s',np.percentile([r[0]+r[3]/1000 for i,r in first.items() if route(r)==labels[i]],[50,95]))
        for d in [1,2,'full']:
            rows = {i:[full[i][0] if d=='full' else d,*r] for (i,t),r in whisper.items() if t==d}
            show('whisper '+str(d),rows)
            show('paired', {i:data[k,d][i] for i in rows})

print('Conservative simulation, A/C, maximum recording prefix 5 s')
for k in 'AC':
    for minimum in [0,.8,.9,.95]:
        results = {}
        for i in labels:
            d = 5 if i in data[k,5] else 'full'
            r = data[k,d][i]
            floor = max(minimum,.85 if r[0]<2 else .75 if r[0]<5 else .6)
            results[i] = route(r,floor) if r[0]>=1 else '?'
        print(k,minimum,Counter((labels[i],value) for i,value in results.items()))
    for d in [1,2,3,5]:
        show('paired 5s '+k+str(d),{i:data[k,d][i] for i in data[k,5]})
    for d in [1,2,3,5,'full']:
        print('uncertain / outside',k,d,Counter('accepted' if route(r)!='?' else 'outside' if r[1] not in ('ru','en','other','empty','nospeech') and r[2]>=(2 if r[0]<1 else .85 if r[0]<2 else .75 if r[0]<5 else .6 if r[0]<10 else .5) else 'uncertain' for r in data[k,d].values()))
for k in 'AC':
    for floor in [2,2.5,3]:
        rows = {i:data[k,5 if i in data[k,5] else 'full'][i] for i in labels}
        decisions = {i:route(r) if r[0]>=floor else '?' for i,r in rows.items()}
        print('min seconds',k,floor,Counter((labels[i],value) for i,value in decisions.items()))
