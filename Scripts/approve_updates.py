"""Reproduce the check from trusted local sources before approving a release."""
import difflib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

from monitor import changes, download, fetch, inspect_package, require

FILES = ["Catalog.json", "PackagePins.json", "PackagePins.sig"]


def run(*cmd, **env):
    subprocess.run(cmd, check=True, env={**os.environ, **env})


def check_master():
    def git(*args):
        return subprocess.check_output(["git", *args], text=True).strip()
    require(git("branch", "--show-current") == "master", "Switch to master first")
    require(not git("status", "--porcelain"), "Start with a clean checkout")
    require(git("ls-remote", "origin", "refs/heads/master").split()[0] == git("rev-parse", "HEAD"),
            "Sync master with origin first")


def candidates(old, live, pins, directory):
    updated = dict(pins)
    catalog = {item["id"]: item for item in old}
    for name, variant, pkg, prior in changes(old, live):
        key = pkg["key"]
        require(key not in updated, f"Already reviewed key: {key}")
        file = directory / (key + ".pkg")
        file.write_bytes(download(key)[0])
        updated[key] = inspect_package(file, name, pkg, pins[prior["key"]] if prior else None)
        print(name, variant, key, updated[key]["sha256"])
        catalog[name] = next(item for item in live if item["id"] == name)
    return list(catalog.values()), updated


def verify_live():
    for delay in (0, 30, 90, 210):
        time.sleep(delay)
        try:
            base = "https://raw.githubusercontent.com/mickeyl/FullBucket/master/"
            if any(fetch(base + name)[0] != Path(name).read_bytes() for name in FILES[1:]):
                print("Waiting for GitHub caches to refresh…")
                continue
            run("swift", "test", "--filter", "liveMetadata", FBM_LIVE_METADATA="1")
            return
        except (OSError, subprocess.CalledProcessError):
            print("Live verification failed. GitHub may still be serving cached files.")
    raise SystemExit("Published. Check the live metadata before proceeding.")


def main(approve):
    require(sys.platform == "darwin", "Run on macOS with the Apple installer tools")
    if approve:
        check_master()
    with tempfile.TemporaryDirectory() as work:
        folder = Path(work)
        export = folder / "live.json"
        run("swift", "test", "--filter", "liveCatalog", FBM_LIVE="1", FBM_EXPORT=str(export))
        original = {f: Path(f).read_bytes() for f in FILES}
        pins = json.loads(original["PackagePins.json"])
        catalog, updated = candidates(json.loads(original["Catalog.json"]), json.loads(export.read_bytes()), pins, folder)
        if updated == pins:
            print("No new package versions.")
            return
        data = json.dumps(updated, sort_keys=True, indent=2) + "\n"
        print("".join(difflib.unified_diff(original["PackagePins.json"].decode().splitlines(True),
                                           data.splitlines(True))))
        if not approve:
            return
        if input("Review the package sources and hashes. Type APPROVE to test, sign and publish: ") != "APPROVE":
            raise SystemExit("Cancelled")
        check_master()
        require(all(Path(f).read_bytes() == original[f] for f in FILES), "Metadata changed during review")
        try:
            Path("Catalog.json").write_text(json.dumps(catalog, ensure_ascii=False, indent=2, separators=(",", " : ")))
            Path("PackagePins.json").write_text(data)
            run("swift", "test", "--filter", "installerHonorsChoices|pinnedCatalog", FBM_CHOICES_DIR=work, FBM_STRICT_REVIEW="1")
            run("Scripts/sign_metadata.sh")
            run("swift", "test")
            run("git", "diff", "--check", "--", *FILES)
            run("git", "commit", "-m", "Approve reviewed Full Bucket packages: " +
                ", ".join(sorted(set(updated) - set(pins))), "--", *FILES)
        except BaseException:
            for name, value in original.items():
                Path(name).write_bytes(value)
            raise
        run("git", "push", "origin", "master")
        verify_live()


if __name__ == "__main__":
    main(sys.argv[1:] == ["--approve"])
