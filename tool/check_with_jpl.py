"""Hesaplanan vakitlerde güneşin gerçek yüksekliğini NASA/JPL Horizons'tan sorar.

Önce: flutter test tool/print_instants.dart
Sonra: python tool/check_with_jpl.py
Hata, dakikaya çevrilerek yazılır (temkin hariç, saf astronomi).
"""
import collections
import csv
import os
import re
import subprocess
import urllib.parse

CURL = os.path.expandvars(r'%SystemRoot%\System32\curl.exe') if os.name == 'nt' else 'curl'

# vakit: (yükseklik, eklenen sâbit dakika)
FIXED = {'sabah': (-18, .5), 'gunes': (0, -1.1), 'israk': (5, -.6), 'isfirariSems': (5, -.5),
         'imsak': (-19, 0), 'aksam': (0, 2.1), 'istibakiNucum': (-10, -1), 'yatsi': (-17, 0), 'isaiSani': (-19, 0)}
rows = collections.defaultdict(list)
for name, lat, lon, prayer, ms in csv.reader(open('build/instants.csv', encoding='utf8')):
    if prayer in FIXED:
        rows[name, lat, lon].append((prayer, int(ms) / 86400000 + 2440587.5 - FIXED[prayer][1] / 1440))
worst = collections.defaultdict(float)
for (name, lat, lon), items in rows.items():
    for i in range(0, len(items), 12):
        part = sorted(items[i:i + 12], key=lambda x: x[1])
        # Her ân ve bir dakika sonrası: yükselme hızı da ölçülsün.
        times = sorted({f'{t + d:.7f}' for _, t in part for d in (0, 1 / 1440)})
        q = {'format': 'text', 'COMMAND': "'10'", 'OBJ_DATA': 'NO', 'EPHEM_TYPE': 'OBSERVER', 'CENTER': "'coord@399'",
             'COORD_TYPE': 'GEODETIC', 'SITE_COORD': f"'{lon},{lat},0'", 'TLIST_TYPE': 'JD', 'TIME_TYPE': 'UT',
             'TLIST': ' '.join(f"'{t}'" for t in times), 'QUANTITIES': "'4'", 'APPARENT': 'AIRLESS',
             'CAL_FORMAT': 'JD', 'CSV_FORMAT': 'YES', 'ANG_FORMAT': 'DEG'}
        # Windows'un sertifika deposunu kullanan curl.
        body = subprocess.run([CURL, '-sS', '--max-time', '40', 'https://ssd.jpl.nasa.gov/api/horizons.api?' + urllib.parse.urlencode(q)], capture_output=True, text=True, check=True).stdout
        m = re.search(r'\$\$SOE(.*?)\$\$EOE', body, re.S)
        if not m: raise SystemExit(body[:1500])
        el = {}
        for line in m[1].strip().splitlines():
            f = [x.strip() for x in line.split(',')]
            el[round(float(f[0]), 5)] = float([x for x in f[1:] if re.match(r'^-?\d+\.\d+$', x)][-1])
        for prayer, t in part:
            a, b = el[round(float(f'{t:.7f}'), 5)], el[round(float(f'{t + 1/1440:.7f}'), 5)]
            err = (FIXED[prayer][0] - a) / (b - a)
            worst[name, prayer] = max(worst[name, prayer], abs(err))
for (name, prayer), v in worst.items():
    print(f'{name:9} {prayer:14} en büyük hata {v * 60:5.1f} saniye')
