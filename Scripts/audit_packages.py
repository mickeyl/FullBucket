"""Generate candidate package pins from a local directory. Review before shipping."""
import hashlib
import json
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

ROOTS = {
    ".component": "/Library/Audio/Plug-Ins/Components",
    ".vst": "/Library/Audio/Plug-Ins/VST",
    ".vst3": "/Library/Audio/Plug-Ins/VST3",
    ".clap": "/Library/Audio/Plug-Ins/CLAP",
    ".aaxplugin": "/Library/Application Support/Avid/Audio/Plug-Ins",
    ".app": "/Applications",
}


def require(condition, detail):
    if not condition:
        raise ValueError(detail)


def audit(file, root, product, package):
    digest = hashlib.sha256(file.read_bytes()).hexdigest()
    if sys.platform == "darwin":
        subprocess.run(["/usr/sbin/pkgutil", "--expand-full", file, root], check=True)
    else:
        def unpack(archive, directory):
            directory.mkdir()
            subprocess.run(["bsdtar", "--no-same-owner", "--no-same-permissions", "-xf",
                            archive, "-C", directory], check=True, timeout=90)
        unpack(file, root)
        require(not any(p.is_symlink() for p in root.rglob("*")), "archive symlink")
        for part in root.glob("*.pkg"):
            for name in ("Payload", "Scripts"):
                source = part / name
                if source.is_file():
                    archive = source.rename(part / (name + ".archive"))
                    if archive.stat().st_size:
                        unpack(archive, source)
    dist = ET.parse(root / "Distribution").getroot()
    for link in (p for p in root.rglob("*") if p.is_symlink()):
        require(link.name == "codesign.dsig" and link.resolve().is_relative_to(root.resolve())
                and link.resolve().is_file(), link)
    require(not any(p.is_file() for p in root.glob("*/Scripts/**/*")), "installer scripts")
    allowed = {"installer-gui-script", "options", "title", "readme", "license",
               "choices-outline", "line", "choice", "pkg-ref", "background"}
    # MPS includes the Packages OS version check for macOS 10.9.
    if hashlib.sha256((root / "Distribution").read_bytes()).hexdigest() != "7c51a9eb33a5c671c81aa467814facee389052060d334a5bb6d9f43b528e0bcc":
        require(all(node.tag in allowed for node in dist.iter()), "distribution logic")
    refs = {node.text for node in dist.findall("pkg-ref")}
    require(refs == {"#" + p.name for p in root.glob("*.pkg")}, refs)
    license_name = dist.find("license").attrib["file"]
    require(license_name in ("license.txt", "license.rtf"), license_name)
    require((root / "Resources/en.lproj" / license_name).is_file(), "license")
    targets = []
    for part in sorted(root.glob("*.pkg")):
        info = ET.parse(part / "PackageInfo").getroot()
        require(info.find("scripts") is None, "script")
        prefix = Path(info.attrib["install-location"])
        payload = part / "Payload"
        bundles = info.findall("bundle") + info.findall("bundle-version/bundle")
        roots = []
        for entry in bundles:
            relative = Path(entry.attrib["path"])
            destination = prefix / relative
            require(str(destination.parent) == ROOTS.get(destination.suffix), destination)
            require(not relative.is_absolute() and ".." not in relative.parts, relative)
            bundle = payload / relative
            roots.append(bundle)
            meta = plistlib.loads((bundle / "Contents/Info.plist").read_bytes())
            identifier = meta["CFBundleIdentifier"]
            require(identifier.lower().startswith(("de.fullbucket.", "com.fullbucket.")), identifier)
            version = meta["CFBundleShortVersionString"]
            if version != package["version"]:
                print("Version:", file.name, destination, version, file=sys.stderr)
            target = dict(path=str(destination), identifier=identifier, version=version)
            if target not in targets:
                targets.append(target)
        for path in payload.rglob("*"):
            if path.is_dir() or any(bundle in path.parents for bundle in roots):
                continue
            extra = prefix / path.relative_to(payload)
            if product == "fbvc" and extra.parent == Path("/Users/Shared/FullBucketMusic") and extra.suffix == ".wav":
                continue
            if extra.stem.lower() == product and extra.suffix == ".ini" and str(extra.parent) in ROOTS.values():
                continue
            raise ValueError(extra)
    require(targets, "no targets")
    return dict(product=product, version=package["version"], sha256=digest, license=license_name, targets=targets)


if __name__ == "__main__":
    pins = {}
    for item in json.loads(Path("Catalog.json").read_text()):
        for pkg in item["packages"][1::2]:
            key = pkg["key"]
            file = Path(sys.argv[1]) / (key + ".pkg")
            try:
                with tempfile.TemporaryDirectory() as work:
                    pins[key] = audit(file, Path(work) / "expanded", item["id"], pkg)
            except Exception as error:
                print(key, error, file=sys.stderr)
    print(json.dumps(pins, sort_keys=True, indent=2))
