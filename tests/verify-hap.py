"""Check a candidate against the deployed baseline using the SDK's own HAP verifier.

Uses only public verification outputs from signed packages. Does not read a signing
configuration, contact any service, access HDC or install an application.
"""
from argparse import ArgumentParser
from hashlib import sha256
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile
import json
import subprocess

ROOT = Path(__file__).resolve().parents[1]


def check(test, message):
    if not test:
        raise SystemExit(message)


def certificate(hap, directory, name, args):
    cert = directory / (name + ".cer")
    profile = directory / (name + ".p7b")
    checked = subprocess.run(
        [args.java, "-jar", str(args.verifier), "verify-app", "-inFile", str(hap),
         "-outCertChain", str(cert), "-outProfile", str(profile)],
        cwd=directory, capture_output=True, timeout=90,
    )
    check(checked.returncode == 0 and cert.is_file() and profile.is_file()
          and cert.stat().st_size and profile.stat().st_size, "SDK signature verification failed for " + name)
    return cert.read_bytes()


def inspect(args):
    with TemporaryDirectory(prefix="inkchat-verify-") as tmp:
        work = Path(tmp)
        prior = certificate(args.previous, work, "baseline", args)
        new = certificate(args.candidate, work, "candidate", args)
        check(new == prior, "Deployment blocked: signing chains differ")
    with ZipFile(args.previous) as archive:
        old = json.loads(archive.read("module.json"))["app"]
    with ZipFile(args.candidate) as archive:
        check(archive.testzip() is None, "Invalid archive checksum")
        data = json.loads(archive.read("module.json"))
        app = data["app"]
        check(app["bundleName"] == old["bundleName"] == "com.inkchat.mobile", "Different bundle name")
        check(app["versionName"] == "3.4.0" and app["versionCode"] == 3040000, "Wrong candidate version")
        check(app["versionCode"] > old["versionCode"], "Version code is not increasing")
        perms = sorted(p["name"] for p in data["module"].get("requestPermissions", []))
        check(perms == ["ohos.permission.INTERNET", "ohos.permission.VIBRATE"], "Unexpected permission set")
        files = archive.namelist()
        check(len(files) == len(set(files)), "Duplicate entries in archive")
        for name in files:
            check(not name.lower().endswith((".p12", ".cer", ".jks", ".p7b", ".db", ".keystore", ".pdf",
                                             ".docx", ".pptx", ".xlsx")) and "sign-config" not in name.lower(),
                  "Found a signing file, database or test document in application payload")
        images = [n for n in files if n.endswith("/mozi.bin")]
        check(len(images) == 1, "Missing pet atlas")
        art = archive.read(images[0])
        check(art == (ROOT / "entry/src/main/resources/rawfile/mozi.bin").read_bytes(), "Stale pet atlas")
        extra = [n for n in files if n.endswith("/mozi_finance.bin")]
        check(len(extra) == 1 and archive.read(extra[0]) == (ROOT / "entry/src/main/resources/rawfile/mozi_finance.bin").read_bytes(), "Missing or stale investor atlas")
        check(any(n.endswith("/modules.abc") and archive.getinfo(n).file_size for n in files), "No compiled ArkTS")
    return dict(bundle=app["bundleName"], version=app["versionName"], versionCode=app["versionCode"],
                previousVersionCode=old["versionCode"], sha256=sha256(args.candidate.read_bytes()).hexdigest(),
                bytes=args.candidate.stat().st_size, permissions=perms, petResourceBytes=len(art),
                signaturesVerified=True, identicalCertificateChain=True, deviceUpgradeTested=False)


if __name__ == "__main__":
    cli = ArgumentParser(description=__doc__)
    cli.add_argument("previous", type=Path)
    cli.add_argument("candidate", type=Path)
    cli.add_argument("--verifier", type=Path, required=True, help="Path to the SDK's hap-sign-tool.jar")
    cli.add_argument("--java", default="java", help="Java command or absolute path")
    params = cli.parse_args()
    params.previous = params.previous.resolve(strict=True)
    params.candidate = params.candidate.resolve(strict=True)
    params.verifier = params.verifier.resolve(strict=True)
    print(json.dumps(inspect(params), indent=2))
