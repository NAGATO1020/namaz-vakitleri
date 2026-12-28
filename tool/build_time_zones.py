"""Ülke -> IANA saat dilimi tablosunu üretir: lib/core/country_zones.g.dart

Kaynak: IANA tzdata (`pip install tzdata`) içindeki zone.tab. Ülke adları iki
şehir listesindeki Türkçe adlardır; eşlenmeyen ad kalırsa betik hata verir.
Çalıştırma: python tool/build_time_zones.py
"""
import gzip
import os
import re

import tzdata

ISO = """
AF Afganistan|AL Arnavutluk|DZ Cezayir|AS Amerikan Samoa|AD Andorra|AO Angola
AI Anguilla, İngiltere;Anguilla|AG Antigua ve Barbuda|AR Arjantin|AM Ermenistan
AW Aruba, Hollanda;Aruba|AU Avustralya|AT Avusturya|AZ Azerbaycan|BH Bahreyn|BD Bangladeş
BB Barbados|BY Beyaz Rusya;Belarus|BE Belçika|BJ Benin|BM Bermuda, İngiltere;Bermuda
BT Bhutan;Butan|BO Bolivya|BA Bosna Hersek|BW Botswana;Botsvana|BR Brezilya|BN Brunei
BG Bulgaristan|BF Burkina Faso|MM Birmanya (Myanmar);Myanmar|BI Burundi|KH Kamboçya
CM Kamerun|CA Kanada|CV Cape Verde;Yeşil Burun|CF Orta Afrika Cumhuriyeti|TD Çad|CL Şili
CN Çin|CO Kolombiya|KM Komorlar|CG Kongo;Kongo Cumhuriyeti|CR Kosta Rika|HR Hırvatistan
CU Küba|CZ Çek Cumhuriyeti|DK Danimarka|DJ Cibuti|DM Dominika|DO Dominik Cumhuriyeti
EC Ekvator|EG Mısır|SV El Salvador|GQ Ekvator Ginesi|ER Eritre|EE Estonya|ET Etiyopya
FK Folkland Adaları, İngiltere|FJ Fiji|FI Finlandiya|FR Fransa|GF Fransız Guyanası
PF Fransız Polinezyası|GA Gabon|GE Gürcistan|DE Almanya|GH Gana|GI Cebelitarık, İngiltere
GR Yunanistan|GL Grönland|GD Grenada|GP Guadalup, Fransa;Guadeloupe|GU Guam, Amerika;Guam
GT Guatemala|GN Gine|GW Gine-Bissau|GY Guyana|HT Haiti|HN Honduras|HU Macaristan|IS İzlanda
IN Hindistan|ID Endonezya|IR İran|IQ Irak|IE İrlanda|IL İsrail|IT İtalya|CI Fildişi Sahili
JM Jamaika|JP Japonya|JO Ürdün|KZ Kazakistan|KE Kenya
TF Fransız Güney Eyaletleri (Kerguelen Adaları)|KI Kiribati|KW Kuveyt|KG Kırgızistan|LA Laos
LV Letonya|LB Lübnan|LS Lesotho|LR Liberya|LY Libya|LT Litvanya|LU Lüksemburg
MK Makedonya;Kuzey Makedonya|MG Madagaskar|MW Malavi|MY Malezya|MV Maldiv Adaları;Maldivler
ML Mali|MT Malta|MH Marşal Adaları|MQ Martinik, Fransa;Martinik|MR Moritanya|MU Mauritius
MX Meksika|FM Mikronezya|MD Moldavya;Moldova|MC Monako|MN Moğolistan|MS Montserrat|MA Fas
MZ Mozambik|NA Namibia;Namibya|NP Nepal|NL Hollanda|CW Hollanda Antilleri
NC Yeni Kaledonya, Fransa;Yeni Kaledonya|NZ Yeni Zelanda|NI Nikaragua|NE Nijer|NG Nijerya
KP Kuzey Kore|GB Kuzey İrlanda;İngiltere;Birleşik Krallık|MP Kuzey Maryana Adaları|NO Norveç
OM Umman|PK Pakistan|PW Palau Adaları;Palau|PA Panama|PG Papua Yeni Gine|PY Paraguay|PE Peru
PH Filipinler|PL Polonya|PT Portekiz|QA Katar|RE Reunion, Fransa;Réunion|RO Romanya
RU Rusya Federasyonu;Rusya|RW Ruanda|SH Saint Helena, İngiltere|VC Santa Vincent ve Grenadinler
SM San Marino|SA Suudi Arabistan|SN Senegal|SC Seyşeller|SL Sierra Leone|SG Singapur
SK Slovakya|SI Slovenya|SB Solomon Adaları|SO Somali|ZA Güney Afrika
GS Güney Georgia ve Güney Sandviç Adaları, İngiltere|KR Güney Kore|ES İspanya|LK Sri Lanka
KN Santa Kitts ve Nevis|LC Saint Lucia|PM Saint Pierre ve Miquelon, Fransa|SD Sudan|SR Surinam
SZ Svaziland|SE İsveç|CH İsviçre|SY Suriye|TW Tayvan|TJ Tacikistan|TZ Tanzanya|TH Tayland
BS Bahama Adaları;Bahamalar|GM Gambiya|TG Togo|TO Tonga|TT Trinidad ve Tobago|TN Tunus
TR Türkiye|TM Türkmenistan|TC Turks ve Caicos Adaları, İngiltere;Turks ve Caicos Adaları
AE Birleşik Arap Emirlikleri|US Amerika Birleşik Devletleri;ABD|UG Uganda|UA Ukrayna|UY Uruguay
UZ Özbekistan|VU Vanuatu|VE Venezuela|VN Vietnam|WS Samoa|YE Yemen
CD Kongo Demokratik Cumhuriyeti|ZM Zambiya|ZW Zimbabve|LI Liechtenstein;Lihtenştayn
KY Cayman Adaları, İngiltere;Cayman Adaları|CX Christmas Adası , Avusturalya|MO Makau (Makao);Macau
YT Mayotte, Fransa;Mayotte|ME Karadağ|NU Niue, Yeni Zelanda;Niue|PS Filistin
MF Saint Martin, Fransa|ST Sao Tome ve Principe|RS Sırbistan;Kosova|SJ Svalbard, Norveç;Svalbard
TL Doğu Timor|TV Tuvalu|VI Virgin Adaları, Amerika|VG Virgin Adaları, İngiltere
WF Vallis ve Futuna, Fransa|BZ Belize|NR Nauru|SS Güney Sudan|AQ Antarktika|HK Hong Kong
PN Pitcairn|PR Porto Riko|VA Vatikan
"""
# zone.tab'ın ülke düzeyinde ayırmadığı yerler
SPECIAL = {
    "Kanarya Adaları": ["Atlantic/Canary"],
    "K.K.T.C.": ["Asia/Famagusta"],
    "K.K.T.C": ["Asia/Famagusta"],
    "Güney Kıbrıs Rum Yönetimi": ["Asia/Nicosia"],
    "Johnston Atoll, Amerika": ["Pacific/Honolulu"],
    "Palmyra Atoll, Amerika": ["Pacific/Pago_Pago"],
    "Wake Adaları, Amerika": ["Pacific/Wake"],
}


def coord(text):
    def one(s):
        sign = -1 if s[0] == "-" else 1
        s = s[1:]
        deg = 2 if len(s) in (4, 6) else 3
        return sign * (int(s[:deg]) + int(s[deg:deg + 2]) / 60)
    lat, lon = re.match(r"([+-]\d+)([+-]\d+)$", text).groups()
    return round(one(lat), 1), round(one(lon), 1)


root = os.path.join(os.path.dirname(__file__), "..")
by_iso, where = {}, {}
tab = os.path.join(os.path.dirname(tzdata.__file__), "zoneinfo", "zone.tab")
for line in open(tab, encoding="utf-8"):
    if line.startswith("#"):
        continue
    iso, where_, zone = line.rstrip("\n").split("\t")[:3]
    by_iso.setdefault(iso, []).append(zone)
    where[zone] = coord(where_)

table = {}
for item in ISO.strip().replace("\n", "|").split("|"):
    iso, names = item.split(" ", 1)
    for name in names.split(";"):
        table[name] = by_iso[iso]
table.update(SPECIAL)

wanted = set()
for asset in ("cities", "fazilet_cities"):
    path = os.path.join(root, "assets", f"{asset}.tsv.gz")
    with gzip.open(path, "rt", encoding="utf-8") as f:
        wanted |= {l[1:].rstrip("\n") for l in f if l.startswith("#")}
missing = sorted(wanted - table.keys())
if missing:
    raise SystemExit(f"Eşlenmeyen ülkeler: {missing}")

used = sorted({z for n in wanted for z in table[n]})
out = [
    "// ÜRETİLMİŞ DOSYA — elle düzenlemeyin (tool/build_time_zones.py).",
    "",
    "/// Şehir listelerindeki ülke adı → o ülkenin IANA saat dilimleri.",
    "const Map<String, List<String>> countryZones = {",
]
for name in sorted(wanted):
    zones = ", ".join(f"'{z}'" for z in table[name])
    out.append(f"  '{name}': [{zones}],")
out += ["};", "", "/// Saat diliminin temsilci şehrinin (enlem, boylam) değeri.",
        "const Map<String, (double, double)> zoneCoordinates = {"]
out += [f"  '{z}': ({where[z][0]}, {where[z][1]})," for z in used]
out += ["};", ""]
target = os.path.join(root, "lib", "core", "country_zones.g.dart")
open(target, "w", encoding="utf-8", newline="\n").write("\n".join(out))
print(len(wanted), "ülke,", len(used), "saat dilimi")
