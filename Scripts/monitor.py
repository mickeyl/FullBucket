"""Read-only Full Bucket package monitor. Only the Mac can approve updates."""
import hashlib
import json
import os
from pathlib import Path
import re
import smtplib
import ssl
import subprocess
import sys
import tempfile
import time
from email.message import EmailMessage
from email.utils import formatdate, make_msgid
from urllib.error import HTTPError
from urllib.request import build_opener, HTTPRedirectHandler, Request

from audit_packages import audit, require

SITE = "https://www.fullbucket.de/music/"
STATE = Path("/state")
MODERN = "VST2 · VST3 · AU"
LEGACY = "N · VST2 · AU"


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def fetch(url, etag=None, limit=2_000_000):
    headers = {"User-Agent": "FullBucket-Review/1 (github.com/mickeyl/FullBucket)"}
    if etag:
        headers["If-None-Match"] = etag
    try:
        with build_opener(NoRedirect).open(Request(url, headers=headers), timeout=45) as response:
            data = response.read(limit + 1)
            require(response.status == 200 and 0 < len(data) <= limit, url)
            return data, response.headers.get("ETag")
    except HTTPError as error:
        if etag and error.code == 304:
            return None, etag
        raise


def download(key, etag=None):
    require(re.fullmatch(r"[a-zA-Z0-9_.-]+_mac(?:clap|aax)?", key), key)
    return fetch(SITE + "dl/" + key.replace(".", "_") + ".pkg", etag, 128 << 20)


def version(value):
    return tuple(map(int, value.split(".")))


def variants(item):
    return dict(zip(item["packages"][::2], item["packages"][1::2], strict=True))


def discover():
    index = fetch(SITE + "vst.html")[0].decode("latin1")
    products = []
    for section in index.split('<div class="overview">')[1:]:
        product = re.search(r'href="([a-z0-9_-]+)\.html"[^>]*>\s*<img src="images/', section)[1]
        latest = re.search(r'class="released">[^<]*?v([0-9.]+)<', section)[1]
        page = fetch(SITE + product + ".html")[0].decode("latin1")
        packages = {}
        for key, number, suffix in re.findall(
                r'href="dl.php\?file=([\w.-]+_mac(?:clap|aax)?)"[^>]*>[^\r\n]*?<b>macOS [\w/]+ Version (\d+\.\d+\.\d+)([^<]*)</b>', page):
            variant = ("CLAP" if key.endswith("macclap") else "AAX" if key.endswith("macaax")
                       else LEGACY if key.endswith("_N_mac") or ".N" in suffix else MODERN)
            if variant not in packages or version(number) > version(packages[variant]["version"]):
                packages[variant] = dict(key=key, version=number)
        require(packages.get(MODERN, {}).get("version") == latest, f"Incomplete catalog for {product}")
        products.append(dict(id=product, version=latest, packages=[v for pair in packages.items() for v in pair]))
        time.sleep(.15)
    require(products and len({p["id"] for p in products}) == len(products), "Invalid catalog")
    return products


def changes(old, new):
    before = {p["id"]: variants(p) for p in old}
    require(before.keys() <= {p["id"] for p in new}, "Products disappeared from catalog")
    for item in new:
        name = item["id"]
        previous = before.get(name, {})
        current = variants(item)
        require(previous.keys() <= current.keys(), f"{name}: missing package variants")
        for variant, pkg in current.items():
            prior = previous.get(variant)
            if prior:
                require(version(pkg["version"]) >= version(prior["version"]), f"{name}: rollback")
                if pkg["key"] == prior["key"]:
                    require(pkg["version"] == prior["version"], f"{name}: reused package key")
                    continue
                require(pkg["version"] != prior["version"], f"{name}: changed key at same version")
            yield name, variant, pkg, prior


def inspect_package(file, name, pkg, previous):
    with tempfile.TemporaryDirectory() as work:
        pin = audit(file, Path(work) / "expanded", name, pkg)
    require(all(t["version"] == pkg["version"] for t in pin["targets"]), "Bundle version mismatch")
    if previous:
        def identity(p):
            return sorted((t["path"], t["identifier"]) for t in p["targets"])
        require(identity(pin) == identity(previous) and pin["license"] == previous["license"],
                "Changed installation paths, identifiers or license file")
    return pin


def save(name, value):
    temp = STATE / (name + ".tmp")
    temp.write_text(json.dumps(value, indent=2))
    temp.replace(STATE / name)


def scan():
    sha = json.loads(fetch("https://api.github.com/repos/mickeyl/FullBucket/commits/master")[0])["sha"]
    require(re.fullmatch("[a-f0-9]{40}", sha), "Invalid GitHub commit")
    base = f"https://raw.githubusercontent.com/mickeyl/FullBucket/{sha}/"
    old, pins = (json.loads(fetch(base + file)[0]) for file in ("Catalog.json", "PackagePins.json"))
    new = discover()
    pending = list(changes(old, new))
    notes = []
    for name, variant, pkg, prior in pending:
        key = pkg["key"]
        with tempfile.TemporaryDirectory() as work:
            data, _ = download(key)
            file = Path(work) / (key + ".pkg")
            file.write_bytes(data)
            try:
                pin = inspect_package(file, name, pkg, pins[prior["key"]] if prior else None)
            except Exception as error:
                raise ValueError(f"{key}: {error}") from error
            notes.append(f"{key} ({variant}) — {'update' if prior else 'new product or format'}\n{pin['sha256']}")
    # Revalidate existing packages without repeatedly transferring unchanged archives.
    cache = STATE / "tags.json"
    tags = json.loads(cache.read_text()) if cache.exists() else {}
    changed = {pkg["key"] for _, _, pkg, _ in pending}
    for item in new:
        for pkg in variants(item).values():
            if pkg["key"] in changed:
                continue
            key = pkg["key"]
            digest = pins[key]["sha256"]
            tag = tags.get(key, {})
            data, etag = download(key, tag.get("etag") if tag.get("digest") == digest else None)
            if data is not None:
                require(hashlib.sha256(data).hexdigest() == digest, f"{key}: checksum changed at same version")
                tags[key] = dict(digest=digest, etag=etag)
                save("tags.json", tags)
            time.sleep(.25)
    print(f"{len(new)} products checked against {sha[:10]}")
    return "\n".join(notes)


def mail(subject, text):
    msg = EmailMessage()
    msg["From"], msg["To"] = os.environ["MAIL_FROM"], os.environ["MAIL_TO"]
    msg["Subject"] = "Full Bucket — " + subject
    msg["Date"], msg["Message-ID"] = formatdate(localtime=True), make_msgid(domain=os.environ["SMTP_HELO"])
    msg.set_content(text)
    with smtplib.SMTP(os.environ["SMTP_HOST"], 25, local_hostname=os.environ["SMTP_HELO"], timeout=30) as smtp:
        smtp.starttls(context=ssl.create_default_context())
        smtp.send_message(msg)
    print("SMTP accepted", msg["Message-ID"])


def run():
    try:
        report = scan()
        status = "review" if report else "ok"
    except Exception as error:
        status, report = "warning", str(error)[:1500] or type(error).__name__
    print(status, report)
    result = dict(status=status, report=report)
    save("result.json", result)
    last = STATE / "sent.json"
    if not last.exists() or json.loads(last.read_text()) != result:
        if status == "review":
            mail("Neue Pakete zur Prüfung", report + "\n\nAuf dem Mac im FullBucket-Repository: make approve-updates")
        elif status == "warning":
            mail("Prüfung fehlgeschlagen", report)
        else:
            mail("Paketprüfung erfolgreich", "Der Full-Bucket-Monitor läuft. Alle Pakete entsprechen dem veröffentlichten Stand.")
        save("sent.json", result)
    if status != "warning":
        (STATE / "ok").touch()


if __name__ == "__main__":
    while True:
        started = time.monotonic()
        try:
            print(time.strftime("%FT%TZ"), "Checking Full Bucket")
            run()
        except Exception as exc:
            print("Monitor failure:", exc)
            if "serve" not in sys.argv:
                raise
            time.sleep(900)
            continue
        if "serve" not in sys.argv:
            break
        time.sleep(max(0, 21600 - (time.monotonic() - started)))
