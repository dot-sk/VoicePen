"""Fetch only public ESC-50 samples. This script never opens the dictation archive."""
import csv
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import re
import subprocess

root = Path('.local/no-speech/esc')
root.mkdir(parents=True, exist_ok=True)
revision = '33c8ce9eb2cf0b1c2f8bcf322eb349b6be34dbb6'
base = f'https://raw.githubusercontent.com/karolpiczak/ESC-50/{revision}'
categories = ['keyboard_typing', 'mouse_click', 'breathing', 'coughing', 'sneezing',
              'door_wood_knock', 'vacuum_cleaner', 'washing_machine', 'rain', 'wind',
              'laughing', 'clock_tick']


def fetch(file):
    dest = root / Path(file).name
    if not dest.is_file():
        temp = dest.with_suffix('.part')
        subprocess.run(['curl', '-fsSL', '--retry', '3', '--max-time', '45', f'{base}/{file}', '-o', temp], check=True)
        temp.replace(dest)
    return dest


rows = list(csv.DictReader(fetch('meta/esc50.csv').open()))
names = []
for category in categories:
    for fold in range(1,6):
        candidates = sorted(r['filename'] for r in rows if r['category']==category and int(r['fold'])==fold)
        assert len(candidates)>=2, category
        names.extend(candidates[:2])
assert all(re.fullmatch(r'[0-9A-Za-z-]+\.wav',name) for name in names)
with ThreadPoolExecutor(5) as pool:
    print('Public clips:', len(list(pool.map(fetch, ['audio/'+name for name in names]))))
