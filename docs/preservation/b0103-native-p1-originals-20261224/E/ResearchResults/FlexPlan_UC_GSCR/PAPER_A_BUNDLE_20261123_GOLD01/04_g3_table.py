"""Render original-coordinate outcomes for every direct weekly G3 attempt in the release."""
import csv
from pathlib import Path


def write_table(root: Path):
    with (root/"04_g3_attempts.csv").open(encoding="utf8", newline="") as f:
        rows = list(csv.DictReader(f))
    body = [r"\subsection{Limits of direct weekly optimization}",
            r"\begin{table}[htbp]\centering\small",
            r"\caption{Direct G3 continuous solves on the 70\% case. The displayed maximum original-model constraint distances are checked against $10^{-7}$. The first MOSEK row reports its original-coordinate disposition. No row contributes an objective bound.}\label{tab:g3}",
            r"\begin{tabular}{lll}\toprule Backend & Code revision & Original-model outcome\\\midrule"]
    for row in rows:
        if row["distance"]:
            note = f"Maximum distance {float(row['distance']):.3g}"
        elif row["code"].startswith("0754707"):
            note = "Slow progress, point rejected"
        else:
            note = "Dyadic backmap checked, 22 categories failed"
        body.append(f"{row['solver']} & \\texttt{{{row['code'][:8]}}} & {note}"+r"\\")
    with (root/"04_additional_methods.csv").open(encoding="utf8",newline="") as f:
        variants=list(csv.DictReader(f))
    transfer=next(row for row in variants if row["method"]=="G3" and row["mode"]=="integer_witness")
    m2=next(row for row in variants if row["method"]=="M2" and row["mode"]=="relaxed")
    ub=float(transfer["objective_EUR2025"])/1e9
    lb=float(m2["qualified_numerical_bound_EUR2025"])/1e9
    extension=(f"The G2 transfer has an annual-equivalent objective of {ub:.6f} billion EUR. "
               f"A separate fixed-reference M2 interaction-proxy relaxation has a numerical lower bound of {lb:.6f} billion EUR. "
               f"The separation between these numerical bounds is {(lb-ub)*1000:.2f} million EUR. "
               "It is a bound separation for this proxy and witness. Both M2 integer runs reached their time limits without an incumbent. "
               "No all-state real-case M1 floor was available. The supplementary ledger records each method, case and generating revision.")
    (root/"04_qualified_extensions.tex").write_text(extension+"\n",encoding="utf8")
    body.extend([r"\bottomrule\end{tabular}\end{table}",
                 r"The direct SDP run also stopped with slow progress and furnished neither a usable primal nor a qualified dual ray. The negative runs in Table~\ref{tab:g3} do not prove infeasibility. A G2 integer point transferred and evaluated on the G0 and G3 models is a separate numerical upper-bound witness. There was no direct weekly mixed-integer SDP or conic optimum.",
                 r"\input{04_qualified_extensions.tex}"])
    (root/"04_numerical_limits.tex").write_text("\n\n".join(body)+"\n",encoding="utf8")
