"""Record already completed R3 publication; no scientific evaluation or solve."""
from pathlib import Path
import datetime
import hashlib
import json
import subprocess
import zipfile

root=Path('E:/ResearchResults/FlexPlan_UC_GSCR/DIRECT_GSCR_FINAL_ACCEPTANCE_BUNDLE_R3_01')
source='ebaffb57feb3a27f2d7d87b745930664f625f935'
verified_remote='8ce1119506c4314b5866e736871b2a52c91191ad'
def git(*args): return subprocess.check_output(['git',*args]).decode().strip()
def sha(path):
    with Path(path).open('rb') as f: return hashlib.file_digest(f,'sha256').hexdigest()
head=git('rev-parse','HEAD')
assert head==verified_remote
assert not git('status','--porcelain','--untracked-files=no')
changes=git('diff','--name-only',source,head).splitlines()
assert len(changes)==92 and all(x.startswith('docs/paper_a/direct_gscr_r3/') for x in changes)
assert not git('diff','--name-only',source,head,'--','src','scripts','test','audit/r3_independent_native_verify.py','audit/test_r3_independent_native_verify.py')
manifest=root/'ARTIFACT_SHA256_MANIFEST.json'
sealed=json.loads(manifest.read_text(encoding='utf-8'))
assert sha(manifest)==(root/'BUNDLE_SHA256.txt').read_text().split()[0]
handoff=root/'DIRECT_GSCR_FINAL_ACCEPTANCE_R3_HANDOFF.md'
blob=subprocess.check_output(['git','show',head+':docs/paper_a/direct_gscr_r3/DIRECT_GSCR_FINAL_ACCEPTANCE_R3_HANDOFF.md'])
assert hashlib.sha256(blob).hexdigest()==sha(handoff)
archive=root.with_suffix('.zip')
receipt=dict(status='PUBLISHED_LOCAL_REMOTE_HEAD_MATCH',utc=datetime.datetime.now(datetime.timezone.utc).isoformat(),
    scientific_status='R3_TECHNICALLY_ACCEPTED_WITH_EXPLICIT_SCOPE_LIMITATIONS',
    source_freeze_commit=source,local_delivery_head=head,verified_remote_head=verified_remote,
    remote_verification='GitHub connector GET branch endpoint after successful normal fast-forward push',
    repository='AlOussama/FlexPlan.jl',branch='codex/paper-a-q5-digest-139',
    remote_branch_url='https://api.github.com/repos/AlOussama/FlexPlan.jl/branches/codex/paper-a-q5-digest-139',
    repository_handoff_url=f'https://github.com/AlOussama/FlexPlan.jl/blob/{head}/docs/paper_a/direct_gscr_r3/DIRECT_GSCR_FINAL_ACCEPTANCE_R3_HANDOFF.md',
    implementation_diff_from_scientific_freeze=[],delivery_diff_documentation_files=len(changes),
    repository_staged_artifact_byte_check=dict(files=92,mismatches=0),
    artifact_manifest_sha256=sha(manifest),scientific_payload_files=len(sealed['files']),
    handoff_sha256=sha(handoff),zip_file=str(archive),
    zip_sha256_external_file=str(archive.with_suffix('.zip.sha256')),
    final_zip_entries=len(sealed['files'])+3,
    seal_rule='Publication receipt excluded from scientific self-manifest and appended to ZIP after publication. Final ZIP SHA is external to avoid recursive hashing.',
    publication_program_sha256=sha(__file__),new_weekly_optimizations=0)
target=root/'PUBLICATION_RECEIPT.json'
target.write_text(json.dumps(receipt,indent=2)+'\n',encoding='utf-8')
with zipfile.ZipFile(archive,'a',zipfile.ZIP_DEFLATED,compresslevel=6) as z:
    name=root.name+'/PUBLICATION_RECEIPT.json'
    assert name not in z.namelist()
    z.write(target,name)
with zipfile.ZipFile(archive) as z:
    assert len(z.namelist())==receipt['final_zip_entries']
    for entry in sealed['files']:
        name=root.name+'/'+entry['path']
        with z.open(name) as f: actual=hashlib.file_digest(f,'sha256').hexdigest()
        assert actual==entry['sha256'] and z.getinfo(name).file_size==entry['bytes'],name
    for p in (manifest,root/'BUNDLE_SHA256.txt',target):
        with z.open(root.name+'/'+p.name) as f: actual=hashlib.file_digest(f,'sha256').hexdigest()
        assert actual==sha(p),p.name
digest=sha(archive)
archive.with_suffix('.zip.sha256').write_text(digest+'  '+archive.name+'\n',encoding='utf-8')
print(json.dumps(dict(delivery_head=head,manifest_sha256=sha(manifest),zip_sha256=digest,
    zip_bytes=archive.stat().st_size,verified_zip_entries=receipt['final_zip_entries'])))
