import csv
import hashlib
import json
import sys
from pathlib import Path

p=Path(__file__).resolve().parent.parent
sha=lambda f:hashlib.sha256(f.read_bytes()).hexdigest()
def table(file, rows):
    with (p/file).open("w",encoding="utf8",newline="") as f:
        w=csv.DictWriter(f,fieldnames=list(rows[0]));w.writeheader();w.writerows(rows)
def readrows(file):
    with (p/file).open(encoding="utf-8-sig",newline="") as f:return list(csv.DictReader(f))
g3=json.loads((p/"03_GATED_SOLVER_NEGATIVES.json").read_text(encoding="utf-8-sig"))["negative_runs"]
derived=[]
for x in g3:
    if x["method"]!="G3":continue
    check=x["original_check"] or {}
    qa=x["QA"] or x["summary"]
    derived.append(dict(solver=x["origin"].split("_")[-1],code=x["code"],state=x["state"],distance=check.get("maximum_constraint_distance",""),poly_residual=check.get("maximum_polynomial_RSOC_violation",""),case_sha256=x["case_sha256"],evidence_sha256=qa["sha256"],evidence_kind="independent review" if x["QA"] else "original summary"))
table("04_g3_attempts.csv",derived)
f=p/"04_build_results.py"; s=f.read_text(encoding="utf8")
if "from runpy import run_path" not in s:
    s=s.replace("import math","import math\nfrom runpy import run_path").replace('plot_style();plot_intervals', 'run_path(str(ROOT/"04_g3_table.py"))["write_table"](ROOT)\n    plot_style();plot_intervals')
    s=s.replace('d=bound("G1",70', '''e=model["G2",70,"MILP"]
    capex=number(e,"CAPEX_EUR2025")/1e9
    op=number(e,"raw_week_OPEX_EUR2025")/1e6
    ann=number(e,"annualized_week_OPEX_EUR2025")/1e9
    re_share=100*number(e,"actual_RE_MWh")/number(e,"actual_load_MWh")
    t.append(f"For the 70\\\\% G2 incumbent, annualized capital is {capex:.3f} billion EUR. Raw operating cost is {op:.2f} million EUR for the week, contributing {ann:.3f} billion EUR after weighting. Realized wind and PV generation accounts for {re_share:.3f}\\\\% of weekly demand.")
    d=bound("G1",70'''.replace('70\\%','70\\\\%').replace('3f}\\%','3f}\\\\%'))
    f.write_text(s,encoding="utf8")
f=p/"04_PAPER_A.tex";s=f.read_text(encoding="utf8").replace("choosing a","choosing a").replace("Both reverses can fail.","Both reverse implications can fail.")
s=s.replace("Each retained region may host synchronous,", "The case combines a 2040 planning parameterization with historical weather and demand chronology. Each retained region may host synchronous,")
s=s.replace("M1 would require a justified real-case lower stiffness matrix and compatible inverse ordering.",r"""For M1, fixed off-diagonals and an enforced diagonal floor $B\ge B_{\min}$ entrywise with $B_{\min}$ a positive-definite Z-matrix yield $B^{-1}\le B_{\min}^{-1}$ entrywise. This follows from $B_{\min}^{-1}-B^{-1}=B_{\min}^{-1}(B-B_{\min})B^{-1}\ge0$. The test $\alpha B_{\min}^{-1}p\le\one$ then suffices for M0. No all-state floor was established across these seven islands.""")
s=s.replace("An M2 neighbour weighting with nonnegative weights and unit diagonal is stronger than the corresponding local burden under its declared assumptions;",r"With fixed entrywise nonnegative $W$ and $W_{ii}=1$, M2 imposes $B\one\ge\alpha Wp$. Since $Wp\ge p$ this implies G1;")
s=s.replace("Calibrating nontrivial physical weights is a separate data question.","A registered nontrivial matrix derived from an eligible reference state tests a particular interaction proxy; independently calibrated physical fault weights would require other data.")
s=s.replace("Each edge condition is one rotated second-order cone.",r"Each edge condition is one rotated second-order cone. With $2uv\ge w^2$, one can pass $(q_{ij}/2,q_{ji},M_{ij})$ directly.")
f.write_text(s,encoding="utf8")
