"""Measure contention under continuous LID (deliberately above capture duty cycle)."""
import subprocess
import sys
import threading
from bench import detector, recordings, work, whisper, np

predict, close = detector(sys.argv[1])
x = next(x[:32000] for i,x in recordings() if len(x)>=32000)
stop = threading.Event()
times = []


def continuously():
    while not stop.is_set():
        times.append(predict(x)[2])


for mode in ('idle','stress'):
    if mode=='stress':
        thread = threading.Thread(target=continuously)
        thread.start()
    try:
        with (work/(mode+('-nemotron' if '--nemotron-only' in sys.argv else '')+'.txt')).open('w') as out:
            subprocess.run([work/'switch',*sys.argv[2:]],stdout=out,check=True)
        if '--nemotron-only' not in sys.argv:
            whisper('compare-'+mode, 12)
    finally:
        if mode=='stress':
            stop.set()
            thread.join()
print('LID p50/p95',np.percentile(times,[50,95]))
close()
