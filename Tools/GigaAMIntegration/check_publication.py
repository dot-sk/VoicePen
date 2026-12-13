"""Exercise the GigaAM publisher offline against prepared private assets."""
import argparse
import hashlib
import json
import os
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

from prepare_publication import MODEL_NAME, NOTICES_NAME

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("assets", type=Path)
parser.add_argument("--nemotron", action="store_true")
parser.add_argument("package", type=Path)
args = parser.parse_args()
repo = Path(__file__).resolve().parents[2]
if args.nemotron:
    sys.path.insert(0,str(repo/'Tools/NemotronIntegration'))
    from publication import NAME as MODEL_NAME, NOTICES as NOTICES_NAME
plan_name='nemotron-publication-plan.json' if args.nemotron else 'gigaam-publication-plan.json'
prepare_tool='Tools/NemotronIntegration/publication.py' if args.nemotron else 'Tools/GigaAMIntegration/prepare_publication.py'
profile='--nemotron' if args.nemotron else '--gigaam'
acceptance_env='NEMOTRON_MODEL_ACCEPTANCE_REPORT' if args.nemotron else 'GIGAAM_MODEL_ACCEPTANCE_REPORT'

assets = args.assets.resolve()
plan = json.loads((assets / plan_name).read_text())
with zipfile.ZipFile(assets / NOTICES_NAME) as archive:
    native = json.loads((assets / "native-package-manifest.json").read_text())
    if args.nemotron:
        assert set(archive.namelist()) == set(plan['noticeMembers'])
        for name,digest in plan['noticeMembers'].items():
            assert hashlib.sha256(archive.read(name)).hexdigest() == digest
    else:
        assert set(archive.namelist()) == set(native["licenses"]) | {"MODEL_PROVENANCE.json", "MODEL_SHA256SUMS"}
        for relative in native["licenses"]:
            assert hashlib.sha256(archive.read(relative)).hexdigest() == native["files"][relative]

with tempfile.TemporaryDirectory(prefix="gigaam-publish-check-", dir="/private/tmp") as temporary:
    root = Path(temporary)
    target = root / "assets"
    mock = root / "bin"
    mock.mkdir()
    subprocess.run(
        [sys.executable, str(repo / prepare_tool), str(target),
         "--model", str(assets / MODEL_NAME), "--package", str(args.package)],
        check=True,
        stdout=subprocess.DEVNULL,
    )
    assert hashlib.sha256((target / NOTICES_NAME).read_bytes()).hexdigest() == plan["assets"][1]["sha256"]
    (target/plan_name).unlink()
    bad=dict(plan,tag='model-assets-v1');(target/plan_name).write_text(json.dumps(bad))
    command=['bash',str(repo/'scripts/publish-model-assets.sh'),profile,str(target)]
    assert subprocess.run(command+['--dry-run'],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL).returncode!=0
    (target/plan_name).write_text(json.dumps(plan))
    release=root/'release.json';release.write_text(json.dumps({'id':123,'tag_name':plan['tag'],'target_commitish':plan['targetCommit'],'draft':False,'immutable':True,'assets':[{'name':a['name'],'size':a['byteSize'],'digest':f"sha256:{a['sha256']}",'state':'uploaded'} for a in plan['assets']]}))
    calls=root/'calls'; gh=mock/'gh';gh.write_text('#!/bin/sh\nprintf "%s\\n" "$*" >> "$MOCK_CALLS"\ncase "$*" in "api repos/dot-sk/VoicePen/releases/tags/"*) cat "$MOCK_RELEASE";; *) exit 90;; esac\n');gh.chmod(0o755)
    curl=mock/'curl';curl.write_text('#!/bin/sh\nexit 22\n');curl.chmod(0o755)
    env=dict(os.environ,PATH=str(mock)+':'+os.environ['PATH'],MOCK_RELEASE=str(release),MOCK_CALLS=str(calls),MOCK_ASSETS=str(target))
    assert subprocess.run(command+['--publish'],env=env,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL).returncode==73
    assert len(calls.read_text().splitlines())==1
    original_gh=gh.read_text()
    gh.write_text('#!/bin/sh\nprintf "%s\\n" "$*" >> "$MOCK_CALLS"\ncase "$*" in "api --paginate --slurp "*) printf "[[]]\\n";; *) printf "HTTP 404\\n" >&2; exit 1;; esac\n')
    rejected=root/'rejected.json'; rejected.write_text(json.dumps({'schema_version':1,'model_artifact':{'accepted':False}}))
    assert subprocess.run(command+['--publish'],env=dict(env,**{acceptance_env:str(rejected)}),stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL).returncode!=0
    assert len(calls.read_text().splitlines())==3
    gh.write_text(original_gh)
    assert subprocess.run(command+['--verify-only'],env=env,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL).returncode!=0
    assert not (target/'verified-model-manifest-entry.json').exists()
    curl.write_text('#!/bin/sh\nwhile [ "$#" -gt 0 ]; do if [ "$1" = "--output" ]; then shift; output="$1"; fi; url="$1"; shift; done\ncp -c "$MOCK_ASSETS/$(basename "$url")" "$output"\n')
    subprocess.run(command+['--verify-only'],env=env,check=True,stdout=subprocess.DEVNULL)
    entry=json.loads((target/'verified-model-manifest-entry.json').read_text()); assert entry['downloadURL']==f"https://github.com/{plan['repository']}/releases/download/{plan['tag']}/{MODEL_NAME}"
    assert json.loads((target/'publication-receipt.json').read_text())['verified'] is True
    curl.write_text('#!/bin/sh\nexit 22\n')
    assert subprocess.run(command+['--verify-only'],env=env,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL).returncode!=0
    assert not (target/'verified-model-manifest-entry.json').exists() and not (target/'publication-receipt.json').exists()

    draft=root/'draft.json'; draft.write_text(json.dumps(dict(json.loads(release.read_text()),draft=True)))
    state=root/'state'; state.write_text('created')
    acceptance=root/'accepted.json'; acceptance.write_text(json.dumps(
        {'accepted':True,'modelSHA256':plan['assets'][0]['sha256'],'runtimeSHA256':plan['runtimeSHA256'],'nativePackageManifestSHA256':plan['nativePackageManifestSHA256']}
        if args.nemotron else {'schema_version':1,'model_artifact':{'accepted':True,'sha256':plan['assets'][0]['sha256']},'runtime_sha256':plan['runtimeSHA256'],'candidate_manifest_sha256':plan['nativePackageManifestSHA256']}))
    gh.write_text('''#!/bin/sh
printf "%s\\n" "$*" >> "$MOCK_CALLS"
phase="$(cat "$MOCK_STATE")"
case "$*" in
  "api repos/dot-sk/VoicePen/releases/tags/"*)
    if [ "$phase" = published ]; then cat "$MOCK_RELEASE"; else printf 'HTTP 404\\n' >&2; exit 1; fi;;
  "api --paginate --slurp repos/dot-sk/VoicePen/releases?per_page=100")
    if [ "$phase" = none ]; then printf '[[]]\\n'; else jq -s '[.]' "$MOCK_DRAFT"; fi;;
  "api repos/dot-sk/VoicePen/immutable-releases --jq .enabled") printf true;;
  "api repos/dot-sk/VoicePen/git/ref/tags/"*) printf 'HTTP 404\\n' >&2; exit 1;;
  "api repos/dot-sk/VoicePen/commits/"*) jq -r .targetCommit "$MOCK_PLAN";;
  "release create "*) printf created > "$MOCK_STATE";;
  "release upload "*) printf uploaded > "$MOCK_STATE";;
  "api repos/dot-sk/VoicePen/releases/123") cat "$MOCK_DRAFT";;
  "api --method PATCH repos/dot-sk/VoicePen/releases/123 -F draft=false -f make_latest=false")
    printf published > "$MOCK_STATE"; cat "$MOCK_RELEASE";;
  *) exit 90;;
esac
''')
    draft_env=dict(env,MOCK_DRAFT=str(draft),MOCK_STATE=str(state),MOCK_PLAN=str(target/plan_name),**{acceptance_env:str(acceptance)})
    calls.write_text('')
    assert subprocess.run(command+['--publish'],env=draft_env,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL).returncode==73
    assert state.read_text()=='created' and len(calls.read_text().splitlines())==2
    state.write_text('none')
    reviewed = json.loads(acceptance.read_text())
    acceptance.write_text(json.dumps(dict(reviewed, **{("runtimeSHA256" if args.nemotron else "runtime_sha256"):"0"*64})))
    assert subprocess.run(command+['--publish'],env=draft_env,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL).returncode!=0
    assert state.read_text()=='none'
    acceptance.write_text(json.dumps(reviewed))
    uploaded = json.loads(draft.read_text())
    bad_digest = json.loads(draft.read_text())
    bad_digest["assets"][0]["digest"] = "sha256:" + "0" * 64
    draft.write_text(json.dumps(bad_digest))
    assert subprocess.run(command+['--publish'],env=draft_env,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL).returncode!=0
    assert state.read_text()=='uploaded'
    state.write_text('none')
    draft.write_text(json.dumps(uploaded))
    curl.write_text('#!/bin/sh\nwhile [ "$#" -gt 0 ]; do if [ "$1" = "--output" ]; then shift; output="$1"; fi; url="$1"; shift; done\ncp -c "$MOCK_ASSETS/$(basename "$url")" "$output"\n')
    subprocess.run(command+['--publish'],env=draft_env,check=True,stdout=subprocess.DEVNULL)
    assert state.read_text()=='published'
    assert json.loads((target/'publication-receipt.json').read_text())['verified'] is True
    release.write_text(json.dumps(dict(json.loads(release.read_text()), immutable=False)))
    assert subprocess.run(command+['--verify-only'],env=draft_env,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL).returncode!=0
    assert not (target/'verified-model-manifest-entry.json').exists()
    assert not (target/'publication-receipt.json').exists()
print('PASS: notices hashes/membership; deterministic archive; legacy tag refusal; existing published/draft release protection; unaccepted model refusal; readback failure/success and stale receipt cleanup; draft publication by ID when tag lookup returns 404. No real publication.')
