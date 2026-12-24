"""Publish the reproducible, aggregate-only views of the independent release."""
import csv
import json
import hashlib
from pathlib import Path
root = Path(__file__).resolve().parent.parent
def H(name):return hashlib.sha256((root/name).read_bytes()).hexdigest()
def read(name):
    with (root/name).open(encoding="utf-8-sig",newline="") as f:return list(csv.DictReader(f))
def dump(name,data):
    with (root/name).open("w",encoding="utf8",newline="") as f:
        w=csv.DictWriter(f,fieldnames=list(data[0]));w.writeheader();w.writerows(data)
out=[]
for source,dest in [("02_FINAL_WEEK168_RESULT_MATRIX.csv","04_reviewed_points.csv"),("02_OBJECTIVE_AND_SOLVER_BOUNDS.csv","04_reviewed_bounds.csv")]:
    rr=read(source)
    rr=[r for r in rr if r["row_id"].startswith("WK08-") and r["row_id"].split("-")[2] in ("BASE","G1","G2") and r["row_id"].split("-")[3] in ("LP","MILP")]
    if len(rr)!=14:raise ValueError([r["row_id"] for r in rr])
    fields=[k for k in rr[0] if not any(('E:\\' in (r[k] or '') or 'D:\\' in (r[k] or '') or 'C:\\' in (r[k] or '') or 'E:/' in (r[k] or '') or 'D:/' in (r[k] or '')) for r in rr)]
    dump(dest,[{k:r[k] for k in fields} for r in rr])
    out.append((source,H(source),dest,H(dest)))
origin=read("03_QUALIFIED_REAL_METHOD_RESULTS.csv")
for r in origin:
    if r["method"]=="M2" and r["mode"]=="relaxed": m2=r
    if r["method"]=="G3" and r["mode"]=="integer_witness": g3=r
dump("04_additional_methods.csv",origin)
ub=float(g3["objective_EUR2025"])/1e9;lb=float(m2["qualified_numerical_bound_EUR2025"])/1e9
text=(f"The G2 transfer has an annual-equivalent objective of {ub:.6f} billion EUR. "
      f"A separate M2 interaction-proxy relaxation has a numerical lower bound of {lb:.6f} billion EUR. "
      f"The separation between these two numerical bounds is {(lb-ub)*1000:.2f} million EUR. "
      "It concerns the registered proxy and transferred witness. Two M2 integer runs reached their time limits without an integer incumbent. "
      "No all-state real-case M1 floor was available. The appendix tables preserve method, case and generating revision for each qualified or rejected outcome.")
(root/"04_qualified_extensions.tex").write_text(text,encoding="utf8")
p=root/"04_REPRODUCIBILITY_AND_LIMITATIONS.md"
s=p.read_text(encoding="utf8").split("## Frozen evidence and file identities")[0].rstrip()
s+="\n\n## Frozen evidence and file identities\n\n| Independent input | SHA-256 | Portable publication table | SHA-256 |\n|---|---|---|---|\n"
for row in out:s+="| "+" | ".join("\x60"+q+"\x60" for q in row)+" |\n"
s+="\nThe published tables retain the reviewed row identities and values. Local storage paths are omitted. The method extension ledger reproduces the compact qualified-method register, while the G3 attempts file includes all archived negative attempts, even when only an original summary exists. See the evidence-kind field. The mathematical review and scoped replay source hashes are indexed in the claim matrix.\n"
p.write_text(s,encoding="utf8")
