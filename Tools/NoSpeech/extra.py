"""Stress cases for end effects, noise floor, and unusually quiet words."""
from study import np, run, silero, work, vad
from commands import words
from private import short


def synthetic():
    for db in [-65,-55,-45,-35,-25]:
        for seed in range(10):
            rng = np.random.default_rng(seed)
            t = np.arange(32000) / 16000
            for name,x in [('white',rng.normal(size=len(t))),
                           ('hum',np.sin(2*np.pi*100*t)),
                           ('alert',np.sin(2*np.pi*700*t)*(t<.35)),
                           ('click',np.arange(len(t))==5000)]:
                yield name, (x*10**(db/20)).astype('f')
    yield 'silence',np.zeros(32000,'f')


def delayed():
    for label,x in short():
        yield label,np.pad(x,(32000,80000-32000-len(x)))
    for i,(label,x) in enumerate(words()):
        if i%10==0:
            yield 'command',np.pad(x,(32000,32000))


if __name__=='__main__':
    silero()
    run('synthetic',synthetic())
    run('delayed',delayed())
