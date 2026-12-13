"""Prepare the pinned GigaAM v4 model, notices and offline publication plan."""

import argparse
import hashlib
import json
import re
import shutil
import subprocess
import zipfile
from pathlib import Path

MODEL_NAME = "gigaam-v4-e2e-rnnt-Q8_0.gguf"
NOTICES_NAME = "gigaam-v4-e2e-rnnt-Q8_0-notices.zip"
MODEL_SHA = "debd6179b9948beba5c60c0944285e577f732610dd50dee1233884e4b46e3e29"
MODEL_SIZE = 255_076_352
MODEL_ID = "gigaam-v4-e2e-rnnt-q8_0"
PACKAGE_ID = "voicepen-gigaam-v4-1"
SOURCE_REPO = "ai-sage/GigaAM-v4"
SOURCE_REVISION = "180301a192bb45bc2b2ca122e0d4aab24ffe7a96"
RUNTIME_COMMIT = "1690f28829bb5690de013b5b9b9d1c387b373209"
REPOSITORY = "dot-sk/VoicePen"
RUNTIME_FILE = (
    "VoicePenGigaAM.xcframework/macos-arm64/"
    "VoicePenGigaAM.framework/Versions/A/VoicePenGigaAM"
)
TAG = "model-assets-gigaam-v4-e2e-rnnt-q8-0-v1"


def sha256(path):
    checksum = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            checksum.update(chunk)
    return checksum.hexdigest()


def write_json(path, value):
    path.write_text(json.dumps(value, indent=2) + "\n")


def validate_native(native):
    model_metadata = native["model"]
    if (
        native["candidate"] != PACKAGE_ID
        or model_metadata["gguf_sha256"] != MODEL_SHA
        or model_metadata["source_repository"] != SOURCE_REPO
        or model_metadata["source_revision"] != SOURCE_REVISION
        or native["source"]["upstream"]["commit"] != RUNTIME_COMMIT
    ):
        raise ValueError("Unexpected model or native package identity")

    runtime_sha = native["files"][RUNTIME_FILE]
    if not re.fullmatch(r"[0-9a-f]{64}", runtime_sha):
        raise ValueError("Invalid native runtime hash")
    licenses = native["licenses"]
    if not licenses or len(set(licenses)) != len(licenses):
        raise ValueError("Expected distinct GigaAM license and provenance files")
    for relative in licenses:
        if not re.fullmatch(r"licenses/[A-Za-z0-9._-]+", relative):
            raise ValueError(f"Invalid notice path: {relative}")
    return runtime_sha


def prepare(root, model, package):
    native_path = package / "manifest.json"
    native = json.loads(native_path.read_text())
    runtime_sha = validate_native(native)
    if sha256(package / RUNTIME_FILE) != runtime_sha:
        raise ValueError("Native binary does not match package manifest")
    if model.stat().st_size != MODEL_SIZE or sha256(model) != MODEL_SHA:
        raise ValueError("Unexpected model artifact")
    contents = {}
    for relative in native["licenses"]:
        path = package / relative
        if path.is_symlink() or not path.is_file():
            raise ValueError(f"Invalid notice path: {relative}")
        data = path.read_bytes()
        if hashlib.sha256(data).hexdigest() != native["files"][relative]:
            raise ValueError(f"Altered notice: {relative}")
        contents[relative] = data
    native_sha = sha256(native_path)
    provenance = {
        "model": native["model"],
        "profile": native["profile"],
        "source": native["source"],
        "runtimePackageID": PACKAGE_ID,
        "nativePackageManifestSHA256": native_sha,
    }
    contents["MODEL_PROVENANCE.json"] = (json.dumps(provenance, indent=2, sort_keys=True) + "\n").encode()
    contents["MODEL_SHA256SUMS"] = f"{MODEL_SHA}  {MODEL_NAME}\n".encode()

    entry = model_entry()
    root.mkdir(parents=True, exist_ok=False)
    destination = root / MODEL_NAME
    subprocess.run(["cp", "-c", str(model), str(destination)], check=True)
    shutil.copyfile(native_path, root / "native-package-manifest.json")
    entry_path = root / "model-manifest-entry.json"
    write_json(entry_path, entry)

    archive = root / NOTICES_NAME
    with zipfile.ZipFile(archive, "x", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as output:
        for name, data in sorted(contents.items()):
            info = zipfile.ZipInfo(name, date_time=(2026, 1, 1, 0, 0, 0))
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            info.compress_type = zipfile.ZIP_DEFLATED
            output.writestr(info, data, compresslevel=9)

    repo = Path(__file__).resolve().parents[2]
    plan = {
        "schemaVersion": 1,
        "publicationState": "not-published",
        "repository": REPOSITORY,
        "tag": TAG,
        "targetCommit": subprocess.check_output(["git", "-C", str(repo), "rev-parse", "HEAD"], text=True).strip(),
        "nativePackageManifestSHA256": native_sha,
        "runtimeSHA256": runtime_sha,
        "modelEntrySHA256": sha256(entry_path),
        "assets": [
            {"name": MODEL_NAME, "byteSize": MODEL_SIZE, "sha256": MODEL_SHA},
            {"name": NOTICES_NAME, "byteSize": archive.stat().st_size, "sha256": sha256(archive)},
        ],
    }
    write_json(root / "gigaam-publication-plan.json", plan)
    (root / "gigaam-publication.sha256").write_text(
        "".join(f"{asset['sha256']}  {asset['name']}\n" for asset in plan["assets"])
    )
    print(json.dumps(plan, indent=2))


def model_entry():
    return {
        "id": MODEL_ID,
        "displayName": "GigaAM v4 E2E RNN-T",
        "version": "v4-e2e-rnnt-q8_0-v1",
        "sizeLabel": "255 MB",
        "sourceRepo": SOURCE_REPO,
        "sourceKind": "GigaAM transcribe.cpp GGUF",
        "backend": "gigaAM",
        "isQuantized": True,
        "supportedLanguageCodes": ["ru", "en"],
        "description": "Automatic Russian and English recognition with greedy RNN-T. Requires Apple Silicon and Metal.",
        "downloadURL": None,
        "artifactFileName": MODEL_NAME,
        "byteSize": MODEL_SIZE,
        "sha256": MODEL_SHA,
        "capabilities": {"timestamps": True},
        "companionArtifacts": [],
        "runtimePackageID": PACKAGE_ID,
    }


def verify_plan(root, acceptance):
    plan = json.loads((root / "gigaam-publication-plan.json").read_text())
    if (
        plan["schemaVersion"] != 1
        or plan["publicationState"] != "not-published"
        or plan["repository"] != REPOSITORY
        or plan["tag"] != TAG
        or not re.fullmatch(r"[0-9a-f]{40}", plan["targetCommit"])
        or [asset["name"] for asset in plan["assets"]] != [MODEL_NAME, NOTICES_NAME]
        or plan["assets"][0] != {"name": MODEL_NAME, "byteSize": MODEL_SIZE, "sha256": MODEL_SHA}
    ):
        raise ValueError("Invalid v4 publication plan")

    native_path = root / "native-package-manifest.json"
    native = json.loads(native_path.read_text())
    native_sha = sha256(native_path)
    runtime_sha = validate_native(native)
    entry_path = root / "model-manifest-entry.json"
    if (
        native_sha != plan["nativePackageManifestSHA256"]
        or runtime_sha != plan["runtimeSHA256"]
        or sha256(entry_path) != plan["modelEntrySHA256"]
        or json.loads(entry_path.read_text()) != model_entry()
    ):
        raise ValueError("Publication plan and model entry must match the v4 package")

    for asset in plan["assets"]:
        path = root / asset["name"]
        if path.is_symlink() or path.stat().st_size != asset["byteSize"] or sha256(path) != asset["sha256"]:
            raise ValueError(f"Asset failed verification: {path.name}")
    with zipfile.ZipFile(root / NOTICES_NAME) as archive:
        names = native["licenses"] + ["MODEL_PROVENANCE.json", "MODEL_SHA256SUMS"]
        if sorted(archive.namelist()) != sorted(names):
            raise ValueError("Unexpected notice archive members")
        for relative in native["licenses"]:
            if hashlib.sha256(archive.read(relative)).hexdigest() != native["files"][relative]:
                raise ValueError(f"Unexpected notice bytes: {relative}")
        if (
            json.loads(archive.read("MODEL_PROVENANCE.json")) != {
                "model": native["model"], "profile": native["profile"], "source": native["source"],
                "runtimePackageID": PACKAGE_ID, "nativePackageManifestSHA256": native_sha,
            }
            or archive.read("MODEL_SHA256SUMS") != f"{MODEL_SHA}  {MODEL_NAME}\n".encode()
        ):
            raise ValueError("Unexpected provenance data")

    if acceptance is not None:
        report = json.loads(acceptance.read_text())
        if (
            report["schema_version"] != 1
            or report["model_artifact"]["accepted"] is not True
            or report["model_artifact"]["sha256"] != MODEL_SHA
            or report["runtime_sha256"] != runtime_sha
            or report["candidate_manifest_sha256"] != native_sha
        ):
            raise ValueError("Publication requires acceptance of this model and runtime")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("assets", type=Path)
    parser.add_argument("--model", type=Path)
    parser.add_argument("--package", type=Path)
    parser.add_argument("--verify", action="store_true")
    parser.add_argument("--acceptance", type=Path)
    args = parser.parse_args()
    if args.verify:
        verify_plan(args.assets.resolve(), args.acceptance)
    elif args.model and args.package:
        prepare(args.assets.resolve(), args.model.resolve(), args.package.resolve())
    else:
        parser.error("Provide --model and --package to prepare a new plan")
