"""Yeni sürümü yayınlar: denetle → GitHub release → update.json.

Önce derle:   flutter build apk --release --split-per-abi
Hazırla:      python tool/publish.py "Sürüm notu"
Yayınla:      python tool/publish.py "Sürüm notu" --publish

`--publish` olmadan yalnızca denetler ve duyuruyu ekrana yazar. Sıra önemli:
dosyalar indirilebilir olmadan duyuru gönderilmez.
"""
import hashlib
import json
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
APKS = ROOT / "build/app/outputs/flutter-apk"
REPO = "NAGATO1020/namaz-vakitleri"
ABIS = ["arm64-v8a", "armeabi-v7a", "x86_64"]
CURL = "C:/Windows/System32/curl.exe"
SDK_TOOLS = max(pathlib.Path("C:/dev/android-sdk/build-tools").iterdir())


def run(*command):
    result = subprocess.run(
        [str(part) for part in command], cwd=ROOT, capture_output=True,
        text=True, encoding="utf-8", errors="replace")
    if result.returncode:
        sys.exit(f"HATA: {command[0]}: {result.stderr or result.stdout}")
    return result.stdout


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    arguments = [a for a in sys.argv[1:] if a != "--publish"]
    if len(arguments) != 1:
        sys.exit(__doc__)
    notes = arguments[0]
    pubspec = (ROOT / "pubspec.yaml").read_text(encoding="utf-8")
    version = re.search(r"^version: ([\d.]+)\+\d+$", pubspec, re.M).group(1)
    previous = json.loads((ROOT / "update.json").read_text(encoding="utf-8"))

    entries, files, codes = {}, [], {}
    for abi in ABIS:
        apk = APKS / f"app-{abi}-release.apk"
        badging = run(SDK_TOOLS / "aapt2.exe", "dump", "badging", apk)
        name = re.search(r"versionName='([^']+)'", badging).group(1)
        codes[abi] = int(re.search(r"versionCode='(\d+)'", badging).group(1))
        if name != version:
            sys.exit(f"HATA: {apk.name} {name} sürümü, pubspec {version}: yeniden derle")
        certificate = run("java", "-jar", SDK_TOOLS / "lib/apksigner.jar",
                          "verify", "--print-certs", apk)
        if "CN=Android Debug" in certificate:
            sys.exit(f"HATA: {apk.name} hata ayıklama anahtarıyla imzalı")
        entries[abi] = {
            "url": f"https://github.com/{REPO}/releases/download/v{version}/{apk.name}",
            "sha256": hashlib.sha256(apk.read_bytes()).hexdigest(),
        }
        files.append(apk)
    if codes["arm64-v8a"] <= previous["versionCode"] and version != previous["versionName"]:
        sys.exit("HATA: yapı numarası (versionCode) artmamış")

    manifest = {
        # versionCode, apkUrl ve mandatory alanlarını yalnızca 1.x okur.
        "versionCode": codes["arm64-v8a"],
        "versionName": version,
        "apkUrl": entries["arm64-v8a"]["url"],
        "notes": notes,
        "mandatory": False,
        "apks": entries,
    }
    print(json.dumps(manifest, ensure_ascii=False, indent=2))
    if "--publish" not in sys.argv:
        return

    if run("git", "branch", "--show-current").strip() != "main":
        sys.exit("HATA: yayın main dalından yapılır")
    if run("git", "status", "--porcelain").strip():
        sys.exit("HATA: işlenmemiş değişiklik var")
    run("git", "push", "origin", "main")
    run("gh", "release", "create", f"v{version}", *files,
        "--repo", REPO, "--target", "main", "--title", version, "--notes", notes)
    for entry in entries.values():
        # Sistemin sertifika deposunu kullanan curl; Python'unki bu bilgisayarda
        # bağlantıyı reddediyor.
        body = subprocess.run([CURL, "-sSfL", "--max-time", "180", entry["url"]],
                              capture_output=True, check=True).stdout
        if hashlib.sha256(body).hexdigest() != entry["sha256"]:
            sys.exit(f"HATA: inen dosya farklı: {entry['url']}")
    (ROOT / "update.json").write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8", newline="\n")
    run("git", "commit", "-m", f"{version} duyurusu\n\nCo-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>", "update.json")
    run("git", "push", "origin", "main")
    print("Yayınlandı.")


if __name__ == "__main__":
    main()
