"""Check ignored replay artifacts. Only print aggregate metrics."""
import json
from pathlib import Path
import re
import numpy as np

ROOT = Path('.local/gigaam-stream-native')


def rows(path):
    lines = path.read_text().splitlines()
    assert len(lines) % 4 == 0
    for i in range(0, len(lines), 4):
        mode, *stats = lines[i].split()
        wall, first, audio, finish, lag, cpu, rss = map(float, stats)
        pairs = [tuple(map(int, x.split(':'))) for x in lines[i+2].split()]
        yield dict(mode=mode, wall=wall, first=first, audio=audio, finish=finish, lag=lag,
                   cpu=cpu, rss=rss/2**20, feeds=list(map(float, lines[i+1].split())),
                   tokens=[t for t, _ in pairs], frames=[f for _, f in pairs], text=lines[i+3])


def words(text):
    return re.findall(r'\w+', text.casefold())


def long_recording():
    a, b = rows(ROOT/'long.txt')
    assert all(a[k] == b[k] for k in ('tokens','frames','text'))
    assert a['frames'][-1] > 7500 and 0 < a['audio'] < 300000
    print('long', len(a['tokens']), 'tokens, peak MiB', a['rss'], b['rss'])


def matrix():
    for context in (320, 160, 640):
        totals = []
        local = []
        for fixture in sorted(ROOT.glob(f'*-{context}.json')):
            ref = json.loads(fixture.read_text())
            a, b, c, batch = rows(fixture.with_suffix('.out'))
            assert [r['mode'] for r in (a,b,c,batch)] == ['1600','997','irregular','batch']
            assert all(a[k] == b[k] == c[k] for k in ('tokens','frames','text'))
            label = fixture.stem.rsplit('-',1)[0]
            bundled, = rows(ROOT / (label+'.batch'))
            assert all(batch[k] == bundled[k] for k in ('tokens','frames','text'))
            duration = (ROOT / (label+'.pcm')).stat().st_size/64
            assert ref['length'] == (int(duration*16)//160-1+3)//4
            if label == 'ru' and context == 320:
                for test in ('test.txt', 'smoke'):
                    replay, = rows(ROOT/test)
                    assert all(a[k] == replay[k] for k in ('tokens','frames','text'))
            assert 0 < a['audio'] < duration and batch['text']
            assert a['frames'] == sorted(a['frames']) and max(a['frames']) < ref['length']
            if label.startswith('local'):
                x, y = words(a['text']), words(batch['text'])
                local.append([a['text']==batch['text'], x==y, x[0]==y[0], x[-1]==y[-1], a['audio']])
            totals.append([a['text']==ref['text'], a['tokens']==ref['tokens'], a['frames']==ref['frames'],
                           words(a['text'])==words(ref['text']), a['text']==batch['text'],
                           words(a['text'])==words(batch['text']), len(a['tokens']),
                           sum(i != j for i,j in zip(a['frames'],ref['frames']))])
        if local:
            print(context,'local batch text words first last',np.sum(local,axis=0)[:4],
                  'first audio ms',np.median(local,axis=0)[-1])
        assert len(totals)>=5
        print(context,len(totals),'text ids frames words batch batch_words tokens shifted',np.sum(totals,axis=0))
        assert all(t[3] for t in totals)
        if context == 320:
            assert all(all(t[:3]) for t in totals)


def tensors():
    names = ['mel','frontend'] + [f'layer{i}' for i in range(19)] + ['encoder']
    sizes = [2048,6144] + [6144]*4 + [4096]*11 + [6144]*5
    def read(name):
        blocks = np.fromfile(ROOT / (name+'.f32'), dtype=np.float32).reshape(-1,sum(sizes))
        return np.split(blocks,np.cumsum(sizes)[:-1],axis=1)
    for name, a, b in zip(names,read('reference'),read('native')):
        assert a.shape == b.shape and len(a)==15
        a, b = a.astype(float), b.astype(float)
        diff = np.abs(a-b)
        cosine = np.sum(a*b)/(np.linalg.norm(a)*np.linalg.norm(b))
        print(name, 'MAE %.7f max %.7f cosine %.7f' % (diff.mean(),diff.max(),cosine))
        assert cosine > .999 and diff.mean() < .001


def paced():
    for label in ('ru','dots'):
        runs = list(rows(ROOT / (label+'.paced')))
        offline = list(rows(ROOT / (label+'.offline')))
        duration = (ROOT / (label+'.pcm')).stat().st_size/64
        assert len(offline)==21 and all(r['text']==runs[-1]['text'] for r in offline)
        assert len(runs)==(23 if label=='ru' else 6) and all(r['mode']=='batch' for r in runs[-2:])
        assert all(r['text']==runs[0]['text'] for r in runs[:-2])
        for kind, group in [('cold',runs[:1]),('warm',runs[1:-2])]:
            feeds = [t for r in group for t in r['feeds']]
            def quantile(values):
                return np.round(np.percentile(values,[50,95]),3)
            lag = max(r['lag'] for r in group)
            print(label, kind, len(group), 'feed',quantile(feeds),'max',max(feeds),
                  'finish',quantile([r['finish'] for r in group]),
                  'first',quantile([r['first'] for r in group]),
                  'lag',lag,'after EOF',quantile([r['wall']-duration for r in group]),
                  'cpu%',round(100*sum(r['cpu'] for r in group)/sum(r['wall'] for r in group),1),
                  'peak MiB',round(max(r['rss'] for r in group),1))
        print(label,'bundled batch ms',np.percentile([r['wall'] for r in offline[1:]],[50,95]))


if __name__ == '__main__':
    matrix()
    long_recording()
    tensors()
    paced()
