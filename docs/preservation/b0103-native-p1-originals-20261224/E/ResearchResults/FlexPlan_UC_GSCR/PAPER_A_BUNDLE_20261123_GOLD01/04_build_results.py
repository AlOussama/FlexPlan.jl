"""Build the manuscript's figures, tables and quantitative sentences from reviewed aggregate CSVs."""
import csv
import math
from runpy import run_path
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

ROOT = Path(__file__).resolve().parent
COLORS = {"BASE": "#4f6471", "G1": "#076564", "G2": "#99481e"}
PANEL = [("BASE", 50), ("G1", 50), ("BASE", 60), ("G1", 60),
         ("BASE", 70), ("G1", 70), ("G2", 70)]


def rows(file):
    with (ROOT / file).open(encoding="utf-8-sig", newline="") as handle:
        return list(csv.DictReader(handle))


def number(row, key):
    val = float(row[key])
    if not math.isfinite(val):
        raise ValueError((row["row_id"], key))
    return val


def outward(value, precision, lower):
    factor = 10**precision
    scaled = math.floor(value*factor) if lower else math.ceil(value*factor)
    return f"{scaled/factor:.{precision}f}"


def plot_style():
    plt.rcParams.update({"font.size": 9, "font.family": "DejaVu Sans",
                         "axes.spines.top": False, "axes.spines.right": False,
                         "axes.labelcolor": "#162733", "text.color": "#162733",
                         "pdf.fonttype": 42, "savefig.facecolor": "white"})


def save(fig, name):
    fig.savefig(ROOT / name, format="pdf", bbox_inches="tight",
                metadata={"CreationDate": None, "ModDate": None})
    plt.close(fig)


def plot_intervals(models, bounds):
    fig, axes = plt.subplots(1, 3, figsize=(7.3, 2.35), constrained_layout=True)
    for ax, quota in zip(axes, (50, 60, 70)):
        names = [m for m, q in PANEL if q == quota]
        for i, name in enumerate(names):
            b = bounds[name, quota, "MILP"]
            lo, hi = [number(b, k) / 1e9 for k in ("numeric_lb_EUR2025", "numeric_ub_EUR2025")]
            ax.plot([i, i], [lo, hi], color=COLORS[name], linewidth=2)
            ax.plot(i, lo, "v", color=COLORS[name], markersize=6)
            ax.plot(i, hi, "^", color=COLORS[name], markersize=6)
            lp = bounds[name, quota, "LP"]
            ax.plot(i, number(lp, "numeric_lb_EUR2025")/1e9, "_", color="#162733", ms=13)
        ax.grid(axis="y", alpha=.2)
        ax.ticklabel_format(axis="y", useOffset=False, style="plain")
        ax.set(xlim=(-.45, len(names)-.55), xticks=range(len(names)), xticklabels=names,
               title=f"{quota}% quota")
    axes[0].set_ylabel("Billion EUR (2025)")
    save(fig, "04_fig_cost.pdf")


def plot_portfolios(models):
    fig, axes = plt.subplots(1, 2, figsize=(7.35, 3.05), sharey=True, constrained_layout=True)
    y = np.arange(len(PANEL))
    for ax, pair, labels in zip(axes, (("GFL_BESS", "GFM_BESS"), ("wind", "PV")),
                                (("GFL battery", "GFM battery"), ("Wind", "PV"))):
        for j, (metric, label, color) in enumerate(zip(pair, labels, ["#086B6A", "#AD542F"])):
            data = [number(models[m,q,"MILP"], metric+"_added_MW")/1000 for m,q in PANEL]
            ax.barh(y+(j-.5)*.34, data, height=.31, color=color, label=label)
        ax.grid(axis="x", alpha=.18)
        ax.set_xlabel("Added capacity (GW)")
        ax.legend(frameon=False, loc="lower center", bbox_to_anchor=(.5,1), ncol=2, fontsize=8)
    axes[0].set(yticks=y, yticklabels=[f"{q}%  {m}" for m,q in PANEL]); axes[0].invert_yaxis()
    save(fig, "04_fig_portfolio.pdf")


def plot_diagnostics(models):
    entries = [(m,q,t) for m,q in PANEL for t in ("LP","MILP")]
    cols = ["G1_failed_hours","G2_failed_hours","G0_failed_hours","M0_failed_hours"]
    values = np.asarray([[int(models[k][c]) for c in cols] for k in entries])
    fig, ax = plt.subplots(figsize=(6.2,4.55), constrained_layout=True)
    im = ax.imshow(values, aspect="auto", cmap="Blues", vmin=0, vmax=168)
    for i,k in enumerate(entries):
        for j,c in enumerate(cols):
            v=values[i,j]; total=168 if j<3 else int(models[k]["M0_defined_hours"])
            label = str(v) if j<3 else (f"{v}/{total}" if total else "n/a")
            ax.text(j,i,label,ha="center",va="center",color="white" if v>76 else "#142c3d",fontsize=8)
    ax.set(xticks=range(4),xticklabels=["G1","G2","G0","M0 (on domain)"],
           yticks=range(len(entries)),yticklabels=[f"{q}%   {m}   {t}" for m,q,t in entries])
    ax.tick_params(length=0);ax.xaxis.tick_top()
    for i in range(1,len(entries)-1,2):ax.axhline(i+.5,color="#d1dce0",lw=.55)
    fig.colorbar(im, ax=ax, fraction=.035, label="Hours failing test")
    save(fig, "04_fig_diagnostics.pdf")


def build():
    data = rows("04_reviewed_points.csv"); bs=rows("04_reviewed_bounds.csv")
    model = {(r["model"],int(r["quota_pct"]),r["integrality"]):r for r in data}
    bounds = {k:next(b for b in bs if b["row_id"]==r["row_id"]) for k,r in model.items()}
    required = {(m,q,t) for m,q in PANEL for t in ("LP","MILP")}
    if set(model)!=required or len(data)!=len(required): raise ValueError("Core row identity changed")
    run_path(str(ROOT/"04_g3_table.py"))["write_table"](ROOT)
    plot_style();plot_intervals(model,bounds);plot_portfolios(model);plot_diagnostics(model)
    def bound(m,q,t,col):return number(bounds[m,q,t],"numeric_"+col+"_EUR2025")/1e9
    def cap(m,q,asset):return number(model[m,q,"MILP"],asset+"_added_MW")/1e3
    t = [r"\section{Weekly results}\label{sec:results}",
         r"\begin{table}[htbp]\centering\small",
         r"\caption{Matched annual-equivalent numerical bounds (billion EUR, 2025). LP is the relaxation's checked lower bound. The integer interval is the native lower bound to incumbent upper bound. Gap is the relative native MILP gap in percent. Bound endpoints are rounded outwards.}",
         r"\begin{tabular}{rlrrrr}\toprule Quota & Model & LP lower & MILP lower & MILP upper & Gap (\%)\\\midrule"]
    for m,q in PANEL:
        b=bounds[m,q,"MILP"]
        t.append(f"{q}\\% & {m} & {outward(bound(m,q,'LP','lb'),4,True)} & {outward(bound(m,q,'MILP','lb'),4,True)} & {outward(bound(m,q,'MILP','ub'),4,False)} & {100*number(b,'relative_gap_fraction'):.3f}"+r"\\")
    t.extend([r"\bottomrule\end{tabular}\label{tab:bounds}\end{table}",
              r"Figure~\ref{fig:cost} shows the integer search intervals against the LP lower bounds. Each panel uses its own scale to resolve within-quota differences."])
    lower,upper={},{}
    for q in (50,60,70):
        lower[q]=bound("G1",q,"MILP","lb")-bound("BASE",q,"MILP","ub")
        upper[q]=bound("G1",q,"MILP","ub")-bound("BASE",q,"MILP","lb")
    t.append("Subtracting opposite endpoints in Table~\\ref{tab:bounds} gives numerical intervals for the G1 minus BASE integer optimum. At 50, 60 and 70\\% they are "
             +", ".join(f"$[{outward(lo,3,True)},{outward(hi,3,False)}]$" for lo,hi in zip(lower.values(),upper.values()))
             +" billion EUR, respectively. These intervals propagate both models' numerical bounds.")
    e=model["G2",70,"MILP"]
    capex=number(e,"CAPEX_EUR2025")/1e9
    op=number(e,"raw_week_OPEX_EUR2025")/1e6
    ann=number(e,"annualized_week_OPEX_EUR2025")/1e9
    re_share=100*number(e,"actual_RE_MWh")/number(e,"actual_load_MWh")
    t.append(f"For the 70\\% G2 incumbent, annualized capital is {capex:.3f} billion EUR. Raw operating cost is {op:.2f} million EUR for the week, contributing {ann:.3f} billion EUR after weighting. Realized wind and PV generation accounts for {re_share:.3f}\\% of weekly demand.")
    d=bound("G1",70,"MILP","ub")-bound("G2",70,"MILP","ub")
    t.append(f"At 70\\%, the G2 incumbent costs {abs(d)*1000:.1f} million EUR "+("less" if d>0 else "more")+" than the G1 incumbent. Their integer search intervals overlap; the incumbent comparison cannot resolve the ordering of the two optima.")
    events=[model["BASE",q,"MILP"] for q in (50,60)]
    t.append("Among the 14 original points, concurrent positive block starts and stops occur only in the 50 and 60"+r"\% BASE integer incumbents. "+
             f"They have {events[0]['SU_SD_positive_overlaps']} and {events[1]['SU_SD_positive_overlaps']} such unit-hour records. "+
             "Subtracting the smaller event count from both sides preserves commitment and relaxes the up/down windows. "
             f"This would remove {number(events[0],'avoidable_overlap_week_EUR2025'):,.2f} and {number(events[1],'avoidable_overlap_week_EUR2025'):,.2f} EUR of raw weekly event charges, respectively. "
             "The bounds table retains the original feasible-point costs.")
    t.extend([r"\begin{figure}[htbp]\centering\includegraphics[width=.95\linewidth]{04_fig_cost.pdf}\caption{Native integer lower (downward triangle) and upper (upward triangle) bounds, with the relaxation lower bound marked by a horizontal tick.}\label{fig:cost}\end{figure}",
              r"\subsection{Where the portfolios change}",
              r"Figure~\ref{fig:port} compares incremental investments in the validated integer incumbents. Battery quantities are converter power ratings. Existing stock is excluded from the bars; the supplementary matrix also gives existing-plus-added totals."])
    t.append("At the 70\\% target, GFL/GFM battery additions are "+
             ", ".join(f"{cap(m,70,'GFL_BESS'):.2f}/{cap(m,70,'GFM_BESS'):.2f} GW ({m})" for m in ("BASE","G1","G2"))
             +". The corresponding added wind/PV capacities are "+
             ", ".join(f"{cap(m,70,'wind'):.2f}/{cap(m,70,'PV'):.2f} GW ({m})" for m in ("BASE","G1","G2"))
             +". These are incumbent portfolios; multiple investment patterns can lie inside the remaining optimality intervals.")
    t.extend([r"\begin{figure}[htbp]\centering\includegraphics[width=.98\linewidth]{04_fig_portfolio.pdf}\caption{Battery converter power and incremental renewable nameplate in each integer incumbent. Within a panel the scale is shared across quotas and methods.}\label{fig:port}\end{figure}",
              r"\subsection{Active constraints and retrospective screens}",
              r"Figure~\ref{fig:diag} applies all four diagnostics to the stored points. G1 and G2 rows are active only in their respective optimization. M0 is a post-solve test on hours meeting the inverse-domain checks."])
    base=model["BASE",50,"LP"]
    t.append(f"Among the six BASE points, only the 50\\% LP has any hours in the M0 domain ({base['M0_defined_hours']} of 168); {base['M0_failed_hours']} fail. "
             "In the other five BASE points, every M0 test is undefined. The passive operator can be indefinite before sufficient eligible source stiffness is added.")
    g=model["G2",70,"MILP"]
    t.append(f"The G2 integer point fails the unscaled G1 test in {g['G1_failed_hours']} hours and M0 in {g['M0_failed_hours']} of {g['M0_defined_hours']} defined hours. The active scaled certificate fails in {g['G2_failed_hours']} hours. This point exposes the distinction between a chosen sufficient certificate and the nonactive inverse screen.")
    t.extend([r"\begin{figure}[htbp]\centering\includegraphics[width=.8\linewidth]{04_fig_diagnostics.pdf}\caption{Hours with at least one negative diagnostic margin below $-10^{-6}$. M0 cells give failures over defined hours. An undefined inverse-domain test is shown as n/a when no hour qualifies.}\label{fig:diag}\end{figure}",
              r"\input{04_numerical_limits.tex}"])
    (ROOT/"04_results.tex").write_text("\n\n".join(t)+"\n",encoding="utf8")
    (ROOT/"04_result_abstract.tex").write_text(f"At a 70\\% wind/PV energy quota, the difference in integer optima between G1 and BASE (no strength constraint) is bracketed numerically by {outward(lower[70],2,True)} to {outward(upper[70],2,False)} billion EUR (2025, annual-equivalent). The fixed-scaled incumbent violates the unscaled test in {g['G1_failed_hours']} hours.",encoding="utf8")
    (ROOT/"04_result_conclusion.tex").write_text(f"At a 70\\% energy quota, the G1 and G2 incumbent objectives differ by {abs(d)*1000:.1f} million EUR on the annual-equivalent scale. Their numerical objective intervals overlap, and the G2 incumbent fails the unscaled row test in {g['G1_failed_hours']} of 168 hours.",encoding="utf8")


if __name__ == "__main__":
    build()
