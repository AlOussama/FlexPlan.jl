import hashlib,json,os,subprocess,tempfile
from pathlib import Path
root=Path(__file__).resolve().parent.parent
repo=Path("D:/Projekte/research-map")
branch="docs/s-gov-project-consolidation-20261024"
ref="refs/heads/"+branch
base="72bbcab3455fc04a8acad514607c97ebcb2a1030"
prefix="papers/paper-a-week168/"
files="""04_PAPER_A.tex 04_PAPER_A.pdf 04_references.bib 04_build_results.py 04_g3_table.py
04_fig_cost.pdf 04_fig_portfolio.pdf 04_fig_diagnostics.pdf 04_reviewed_points.csv 04_reviewed_bounds.csv
04_additional_methods.csv 04_g3_attempts.csv 04_results.tex 04_numerical_limits.tex
04_qualified_extensions.tex 04_result_abstract.tex 04_result_conclusion.tex
04_PAPER_CLAIM_TO_EVIDENCE.csv 04_REPRODUCIBILITY_AND_LIMITATIONS.md 04_BUILD.log 04_PAPER_A.log""".split()
env=os.environ.copy()
def raw(*args,data=None):
    return subprocess.run(["git","-C",str(repo),*args],input=data,capture_output=True,check=True,env=env).stdout
def git(*args,data=None):return raw(*args,data=data).decode("utf8").strip()
if git("ls-remote","--heads","origin",ref).split()[0]!=base:raise ValueError("Branch changed")
assert not git("ls-tree","-r","--name-only",base,prefix)
local=git("rev-parse","HEAD")
work=Path(tempfile.mkdtemp(prefix="publish-",dir=root/"04_WORK"));env["GIT_INDEX_FILE"]=str(work/"index")
git("read-tree",base)
hashes={}
for file in files:
    b=(root/file).read_bytes()
    if file.endswith((".csv",".py",".tex",".md",".bib",".log")):
        assert not any(k in b for k in [b"\\ResearchResults\\",b"E:/ResearchResults/",b"\\Users\\User",b"LicenseID"]),file
    blob=git("hash-object","-w","--stdin",data=b)
    git("update-index","--add","--cacheinfo",f"100644,{blob},{prefix}{file}")
    hashes[file]={"sha256":hashlib.sha256(b).hexdigest(),"blob":blob,"bytes":len(b)}
tree=git("write-tree")
commit=git("commit-tree",tree,"-p",base,"-m","Publish weekly system-strength certificate study and reproducible aggregate evidence")
assert set(git("diff-tree","-r","--no-commit-id","--name-only",base,commit).splitlines())=={prefix+f for f in files}
git("push","origin",commit+":"+ref)
assert git("ls-remote","--heads","origin",ref).split()[0]==commit
assert git("rev-parse","HEAD")==local
for n,meta in hashes.items():
    assert hashlib.sha256(raw("cat-file","-p",commit+":"+prefix+n)).hexdigest()==meta["sha256"]
result=dict(branch=branch,commit=commit,parent=base,tree=tree,remote_parity=True,unchanged_main=local,paper_path=prefix,files=hashes,build_type="Tectonic + BibTeX; original independent numerics; no submission")
(root/"04_PAPER_PUBLICATION.json").write_text(json.dumps(result,indent=2)+"\n",encoding="utf8")
print(commit,tree)
for k in ("04_PAPER_A.tex","04_PAPER_A.pdf","04_PAPER_CLAIM_TO_EVIDENCE.csv","04_BUILD.log","04_PAPER_A.log"):print(k,hashes[k]["sha256"])
