"""assets/fazilet_cities.tsv.gz'deki her sehre sitedeki sayfa yolunu ekler.

Site 2026 sonunda yenilendi: eski `api/cms` uclari vakit vermiyor (robots.txt
de kapatiyor), vakitler herkese acik sehir sayfalarinda:
    https://fazilettakvimi.com/tr/namaz-vakitleri/<yol>/
Yollar sitenin kendi haritasindan alinir ve adla eslestirilir.

Cikti satiri:  <cityId>\t<sehir adi>\t<yol>      (yol: isvicre/fribourg, istanbul)

Kullanim:  python -X utf8 tool/link_fazilet_pages.py
"""
from __future__ import annotations

import gzip
import re
import unicodedata
import urllib.request
from pathlib import Path

ASSET = Path(__file__).resolve().parent.parent / "assets/fazilet_cities.tsv.gz"
SITEMAP = "https://fazilettakvimi.com/sitemaps/namaz-vakitleri-tr.xml"
FOLD = str.maketrans({"ı": "i", "İ": "i", "ß": "ss", "ø": "o", "Ø": "o", "ł": "l", "Ł": "l",
                      "đ": "d", "Đ": "d", "æ": "ae", "œ": "oe", "Œ": "oe"})


def slug(text: str, apostrophe: str = "") -> str:
    text = re.sub(r"['’`ʻ‘]", apostrophe, text).translate(FOLD).lower()
    text = "".join(c for c in unicodedata.normalize("NFKD", text) if not unicodedata.combining(c))
    return re.sub(r"[^a-z0-9]+", "-", text).strip("-")


def main() -> int:
    request = urllib.request.Request(SITEMAP, headers={"User-Agent": "NamazVakitleri/2 (build tool)"})
    xml = urllib.request.urlopen(request, timeout=60).read().decode("utf-8")
    paths = {p.strip("/") for p in re.findall(r"<loc>https://fazilettakvimi\.com/tr/namaz-vakitleri/([^<]*)</loc>", xml)}

    out, missing, country = [], [], ""
    with gzip.open(ASSET, "rt", encoding="utf-8") as fh:
        for line in fh.read().splitlines():
            if line.startswith("#"):
                country = line[1:]
                out.append(line)
                continue
            if not line:
                continue
            city_id, name = line.split("\t")[:2]
            prefix = "" if country == "Türkiye" else slug(country.replace(".", "")) + "/"
            plain = re.sub(r"\[\d+\]", "", name)
            options = [slug(name), slug(plain), slug(plain, "-")]
            options += [o + "-2" for o in options]
            path = next((prefix + o for o in options if prefix + o in paths), "")
            if not path:
                missing.append((country, name))
            out.append(f"{city_id}\t{name}\t{path}")

    total = sum(1 for l in out if not l.startswith("#"))
    print(f"{total - len(missing)}/{total} sehir eslesti; eslesmeyen: {missing}")
    if len(missing) > total * 0.01:
        print("HATA: cok fazla eksik, site yapisi degismis olabilir; dosya yazilmadi")
        return 1
    ASSET.write_bytes(gzip.compress(("\n".join(out) + "\n").encode("utf-8"), 9, mtime=0))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
