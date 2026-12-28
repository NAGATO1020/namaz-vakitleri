"""NASA/JPL Horizons'tan günlük güneş tablosu çıkarır: lib/domain/sun_table.dart

Çalıştırma: python tool/make_sun_table.py
Tablo dünya geneli içindir (yerin merkezinden bakış); hiçbir şehir sorulmaz.
"""
import datetime
import os
import pathlib
import re
import subprocess
import urllib.parse

CURL = os.path.expandvars(r'%SystemRoot%\System32\curl.exe') if os.name == 'nt' else 'curl'
START, STOP = datetime.date(2025, 12, 28), datetime.date(2050, 1, 4)


def ask(center, quantity):
    q = {'format': 'text', 'COMMAND': "'10'", 'OBJ_DATA': 'NO', 'EPHEM_TYPE': 'OBSERVER',
         'START_TIME': f"'{START}'", 'STOP_TIME': f"'{STOP}'", 'STEP_SIZE': "'1 d'",
         'CSV_FORMAT': 'YES', 'EXTRA_PREC': 'YES', 'ANG_FORMAT': 'DEG', 'QUANTITIES': f"'{quantity}'", **center}
    body = subprocess.run([CURL, '-sS', '--max-time', '60', 'https://ssd.jpl.nasa.gov/api/horizons.api?' + urllib.parse.urlencode(q)],
                          capture_output=True, text=True, check=True).stdout
    m = re.search(r'\$\$SOE(.*?)\$\$EOE', body, re.S)
    if not m:
        raise SystemExit(body[:1500])
    return [[float(x) for x in line.split(',')[3:] if x.strip()] for line in m[1].strip().splitlines()]


position = ask({'CENTER': "'500@399'"}, 2)
# Görünen yıldız zamanı, Greenwich boylamında.
sidereal = ask({'CENTER': "'coord@399'", 'COORD_TYPE': 'GEODETIC', 'SITE_COORD': "'0,0,0'"}, 7)
days = (STOP - START).days + 1
if not len(position) == len(sidereal) == days:
    raise SystemExit(f'Eksik satır: {len(position)}, {len(sidereal)}, beklenen {days}')
declination, equation = [], []
for (ra, dec), (gast,) in zip(position, sidereal):
    declination.append(round(dec * 36000))
    # 00:00 UT'de güneşin saat açısı − 180°: zaman denklemi.
    equation.append(round(((gast * 15 - ra) % 360 - 180) * 24000))


def block(name, values):
    lines, line = [], ' '
    for v in values:
        if len(line) + len(str(v)) + 2 > 100:
            lines.append(line)
            line = ' '
        line += f' {v},'
    return f'const {name} = <int>[\n' + '\n'.join(lines + [line]) + '\n];\n'


pathlib.Path(__file__).resolve().parent.parent.joinpath('lib/domain/sun_table.dart').write_text(f'''// ÜRETİLDİ: tool/make_sun_table.py — elle değiştirme.
// Kaynak: NASA/JPL Horizons, güneşin her gün 00:00 UT'deki görünen konumu.

/// İlk satırın günü ({START}), 1970'ten beri gün.
const sunTableStart = {(START - datetime.date(1970, 1, 1)).days};

/// Meyil, yay saniyesinin onda biri.
{block('sunDeclination', declination)}
/// Zaman denklemi, sâniyenin yüzde biri.
{block('sunEquation', equation)}''', encoding='utf-8', newline='\n')
print(days, 'gün;', min(equation) / 6000, max(equation) / 6000, 'dk')
