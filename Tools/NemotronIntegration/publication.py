"""Prepare verified English GGUF assets and deterministic redistribution notices."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import zipfile

REPO = Path(__file__).resolve().parents[2]
NAME = 'nemotron-speech-streaming-en-0.6b-Q8_0.gguf'
NOTICES = NAME.removesuffix('.gguf') + '-notices.zip'
DIGEST = '90d8c89714cd31efc88be62a40c6b2bea57e0cc2063af1ffe2c28f1a228ca110'
SIZE = 729650176
TAG = 'model-assets-nemotron-speech-streaming-en-0-6b-q8-0-v1'
PACKAGE = 'voicepen-gigaam-v4-1'
RUNTIME = 'VoicePenGigaAM.xcframework/macos-arm64/VoicePenGigaAM.framework/Versions/A/VoicePenGigaAM'
LICENSES = ['LICENSE.transcribe', 'LICENSE.ggml', 'LICENSE.miniz']


def sha(path):
    with path.open('rb') as source:
        digest = hashlib.sha256()
        for chunk in iter(lambda: source.read(1024*1024), b''):
            digest.update(chunk)
        return digest.hexdigest()


def write(path, data):
    path.write_text(json.dumps(data, indent=2, sort_keys=True) + '\n')


def entry():
    manifest = json.loads((REPO/'VoicePen/Resources/model-manifest.json').read_text())
    model = next(m for m in manifest['compatibleModels'] if m['backend']=='nemotron')
    if (model['sha256'], model['byteSize'], model['runtimePackageID'], model['artifactFileName']) != (DIGEST, SIZE, PACKAGE, NAME):
        raise ValueError('Unexpected Nemotron profile')
    model['downloadURL'] = None
    model['description'] = 'English greedy RNN-T on Metal.'
    return model


def native_identity(package):
    manifest = package/'manifest.json'
    native = json.loads(manifest.read_text())
    if native['candidate'] != PACKAGE or native['source']['upstream']['commit'] != '1690f28829bb5690de013b5b9b9d1c387b373209':
        raise ValueError('Unexpected native package')
    if sha(package/RUNTIME) != native['files'][RUNTIME]:
        raise ValueError('Native binary differs from manifest')
    profiles = json.loads((REPO/'Vendor/transcribe.spm/asr-profiles.json').read_text())
    english = profiles['profiles']['nemotron-speech-english-0.6b']
    if (profiles['runtimePackageID'],profiles['runtimeSHA256'],profiles['nativePackageManifestSHA256'],english['artifactSHA256'],english['artifactBytes']) != (PACKAGE,native['files'][RUNTIME],sha(manifest),DIGEST,SIZE):
        raise ValueError('Native ASR profiles do not match the candidate')
    return native, sha(manifest)


def prepare(root, model, package):
    if model.stat().st_size != SIZE or sha(model) != DIGEST:
        raise ValueError('Unexpected GGUF')
    native, native_sha = native_identity(package)
    contents = {'ASR_PROFILES.json':(REPO/'Vendor/transcribe.spm/asr-profiles.json').read_bytes()}
    for name in LICENSES:
        path = package/'licenses'/name
        if sha(path) != native['files']['licenses/'+name]:
            raise ValueError('Altered runtime notice')
        contents['runtime/'+name] = path.read_bytes()
    for name in ['LICENSE','NOTICE']:
        contents[name] = (REPO/'VoicePen/Resources'/f'Nemotron-{name.title()}.txt').read_bytes()
    provenance = {
        'runtimePackageID': PACKAGE, 'runtimeSHA256': native['files'][RUNTIME],
        'nativePackageManifestSHA256': native_sha, 'source': native['source'],
        'model': {'repository':'nvidia/nemotron-speech-streaming-en-0.6b','revision':'ef3bf40'},
        'conversion': {'repository':'handy-computer/nemotron-speech-streaming-en-0.6b-gguf','revision':'7df420cc3fb915a3b334560dac712af44fc41ef5','quantization':'Q8_0'},
        'modelSHA256': DIGEST,
    }
    contents['PROVENANCE.json'] = (json.dumps(provenance, indent=2, sort_keys=True)+'\n').encode()
    root.mkdir(parents=True, exist_ok=False)
    subprocess.run(['cp','-c',str(model),str(root/NAME)],check=True)
    write(root/'model-manifest-entry.json',entry())
    shutil.copyfile(package/'manifest.json',root/'native-package-manifest.json')
    with zipfile.ZipFile(root/NOTICES,'x',compression=zipfile.ZIP_DEFLATED) as out:
        for name, data in sorted(contents.items()):
            info=zipfile.ZipInfo(name,date_time=(2026,1,1,0,0,0))
            info.create_system=3
            info.external_attr=0o100644<<16
            info.compress_type=zipfile.ZIP_DEFLATED
            out.writestr(info,data,compresslevel=9)
    plan={
        'schemaVersion':1,'repository':'dot-sk/VoicePen','tag':TAG,'publicationState':'not-published',
        'targetCommit':subprocess.check_output(['git','-C',str(REPO),'rev-parse','HEAD'],text=True).strip(),
        'nativePackageManifestSHA256':native_sha,'runtimeSHA256':native['files'][RUNTIME],
        'modelEntrySHA256':sha(root/'model-manifest-entry.json'),
        'noticeMembers':{name:hashlib.sha256(data).hexdigest() for name,data in contents.items()},
        'assets':[{'name':name,'byteSize':(root/name).stat().st_size,'sha256':sha(root/name)} for name in [NAME,NOTICES]],
    }
    write(root/'nemotron-publication-plan.json',plan)
    print(json.dumps(plan,indent=2))


def verify(root, acceptance=None):
    plan=json.loads((root/'nemotron-publication-plan.json').read_text())
    if (plan['schemaVersion'],plan['repository'],plan['tag'],plan['publicationState']) != (1,'dot-sk/VoicePen',TAG,'not-published'):
        raise ValueError('Invalid publication plan')
    if [a['name'] for a in plan['assets']] != [NAME,NOTICES] or plan['assets'][0] != {'name':NAME,'byteSize':SIZE,'sha256':DIGEST}:
        raise ValueError('Invalid asset identities')
    for a in plan['assets']:
        path=root/a['name']
        if path.is_symlink() or path.stat().st_size != a['byteSize'] or sha(path) != a['sha256']:
            raise ValueError('Asset changed')
    if json.loads((root/'model-manifest-entry.json').read_text()) != entry() or sha(root/'model-manifest-entry.json') != plan['modelEntrySHA256']:
        raise ValueError('Model entry changed')
    native=json.loads((root/'native-package-manifest.json').read_text())
    if sha(root/'native-package-manifest.json') != plan['nativePackageManifestSHA256'] or native['files'][RUNTIME] != plan['runtimeSHA256']:
        raise ValueError('Native package changed')
    with zipfile.ZipFile(root/NOTICES) as archive:
        expected_names = {'ASR_PROFILES.json','LICENSE','NOTICE','PROVENANCE.json'} | {'runtime/'+name for name in LICENSES}
        if set(archive.namelist()) != expected_names or set(plan['noticeMembers']) != expected_names:
            raise ValueError('Required notices missing')
        for name in ['LICENSE','NOTICE']:
            if archive.read(name) != (REPO/'VoicePen/Resources'/f'Nemotron-{name.title()}.txt').read_bytes():
                raise ValueError('Model terms differ from reviewed notices')
        if archive.read('ASR_PROFILES.json') != (REPO/'Vendor/transcribe.spm/asr-profiles.json').read_bytes():
            raise ValueError('Profile provenance changed')
        for name in LICENSES:
            if hashlib.sha256(archive.read('runtime/'+name)).hexdigest() != native['files']['licenses/'+name]:
                raise ValueError('Runtime notice changed')
        if set(archive.namelist()) != set(plan['noticeMembers']):
            raise ValueError('Unexpected notice members')
        for name,digest in plan['noticeMembers'].items():
            if hashlib.sha256(archive.read(name)).hexdigest() != digest:
                raise ValueError('Notice changed')
    if acceptance:
        report=json.loads(acceptance.read_text())
        if report.get('accepted') is not True or report.get('modelSHA256') != DIGEST or report.get('runtimeSHA256') != plan['runtimeSHA256'] or report.get('nativePackageManifestSHA256') != plan['nativePackageManifestSHA256']:
            raise ValueError('Acceptance does not cover these weights and runtime')
    return plan


if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('assets',type=Path)
    parser.add_argument('--model',type=Path)
    parser.add_argument('--package',type=Path)
    parser.add_argument('--verify',action='store_true')
    parser.add_argument('--acceptance',type=Path)
    args=parser.parse_args()
    if args.verify:
        verify(args.assets,args.acceptance)
    elif args.model and args.package:
        prepare(args.assets,args.model,args.package)
    else:
        parser.error('Provide --model and --package')
