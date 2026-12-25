"""Check the persisted BASE SOC-WR MOSEK ACC model against its original MPS."""
from collections import Counter
import csv
import hashlib
import json
import os
from pathlib import Path
import struct
import sys

import numpy as np

ROOT = Path(__file__).resolve().parent
MODEL = ROOT / "SOC-WR"
RUN = ROOT / "SOC-WR_mosek_conic"
MOSEK_HOME = Path(os.environ["MOSEK_11_0_INSTALLDIR"]) / "tools/platform/win64x86"
dll = os.add_dll_directory(str(MOSEK_HOME / "bin"))
sys.path.insert(0,str(MOSEK_HOME / "purepython/3"))
import mosek


def sha(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def record_arrays(hasher, arrays, types, sort=False):
    a = [np.asarray(x,dtype=t) for x,t in zip(arrays,types)]
    order = np.lexsort((a[1],a[0])) if sort else slice(None)
    for series in a:
        hasher.update(np.ascontiguousarray(series[order]).tobytes())


def preserved(task):
    n,m = task.getnumvar(), task.getnumcon()
    assert task.getnumintvar()==0 and task.getnumbarvar()==0 and task.getnumdjc()==0
    assert task.getnumcone()==0 and task.getqobj()[0]==0
    assert task.getobjsense()==mosek.objsense.minimize
    matrix,bounds,cost,names = [hashlib.sha256() for _ in range(4)]
    cost.update(struct.pack("<d",task.getcfix()))
    for i in range(n):
        names.update(task.getvarname(i).encode()+b"\0")
    for i in range(m):
        names.update(task.getconname(i).encode()+b"\0")
    for a in range(0,n,4096):
        b=min(a+4096,n)
        kind,lo,hi=task.getvarboundslice(a,b)
        record_arrays(bounds,([int(k) for k in kind],lo,hi),("<i4","<f8","<f8"))
        record_arrays(cost,[task.getcslice(a,b)],["<f8"])
    for a in range(0,m,4096):
        b=min(a+4096,m)
        kind,lo,hi=task.getconboundslice(a,b)
        record_arrays(bounds,([int(k) for k in kind],lo,hi),("<i4","<f8","<f8"))
        record_arrays(matrix,task.getarowslicetrip(a,b),("<i4","<i4","<f8"),sort=True)
    return dict(variables=n,scalar_rows=m,linear_matrix_sha256=matrix.hexdigest(),
                row_and_column_bounds_sha256=bounds.hexdigest(),objective_constant_and_vector_sha256=cost.hexdigest(),
                all_row_and_column_names_sha256=names.hexdigest())


def review():
    original = MODEL / "native.mps"
    final = RUN / "native_cones.task.gz"
    ledger_file = RUN / "cone_columns.csv"
    assert sha(original)==json.loads((MODEL/"independent_base_model_review.json").read_bytes())["base_mps_sha256"]
    with ledger_file.open(encoding="utf-8",newline="") as stream:
        ledger = list(csv.DictReader(stream))
    byname = {r["row"]:r for r in ledger}
    byoffset = {int(r["first_afe"]):r for r in ledger}
    assert len(ledger)==len(byname)==len(byoffset)==26208
    counts = Counter()
    with mosek.Task() as t:
        t.putdouparam(mosek.dparam.data_tol_aij_huge,1e19)
        t.readdata(str(original))
        before=preserved(t)
        assert t.getnumacc()==t.getnumafe()==0
        seen=set()
        for k in range(t.getnumcon()):
            if t.getnumqconknz(k)==0:
                continue
            name=t.getconname(k)
            assert name not in seen and name in byname
            seen.add(name)
            source=byname[name]
            nz,ii,jj,val=t.getqconk(k)
            n=int(source["dimension"])
            assert nz==n and list(ii)==list(jj) and len(set(ii))==n and n in (3,4)
            # In the MOSEK MPS reader, the Hessian diagonal is twice the
            # polynomial coefficient because the convention is 1/2 x'Qx.
            positives=[i for i,v in zip(ii,val) if v==2.]
            negatives=[i for i,v in zip(ii,val) if v==-2.]
            assert len(positives)==1 and len(negatives)==n-1
            assert t.getvarname(positives[0])==source["t"]
            target_tail=[source["x"],source["y"]]+([source["z_if_present"]] if n==4 else [])
            assert set(target_tail)=={t.getvarname(i) for i in negatives}
            kind,lo,hi=t.getvarbound(positives[0])
            assert kind in (mosek.boundkey.lo,mosek.boundkey.ra,mosek.boundkey.fx) and lo>=0.
            kind,lo,hi=t.getconbound(k)
            assert kind==mosek.boundkey.lo and lo==0. and not any(t.getarow(k)[2])
            counts[n]+=1
        assert seen==set(byname) and counts=={3:17472,4:8736}
    expected_afes=sum(n*freq for n,freq in counts.items())
    with mosek.Task() as t:
        t.readdata(str(final))
        assert preserved(t)==before
        assert t.getnumacc()==26208 and t.getnumafe()==expected_afes
        assert all(t.getnumqconknz(k)==0 for k in range(t.getnumcon()))
        matched=set()
        used_afes=set()
        for k in range(t.getnumacc()):
            afes=list(t.getaccafeidxlist(k))
            row=byoffset[afes[0]]
            assert row["row"] not in matched
            matched.add(row["row"])
            n=int(row["dimension"])
            assert t.getaccn(k)==n and t.getdomainn(t.getaccdomain(k))==n
            assert t.getdomaintype(t.getaccdomain(k))==mosek.domaintype.quadratic_cone
            assert not any(t.getaccb(k)) and afes==list(range(afes[0],afes[0]+n))
            cols=[row["t"],row["x"],row["y"]]+([row["z_if_present"]] if n==4 else [])
            for afe,name in zip(afes,cols):
                assert afe not in used_afes
                used_afes.add(afe)
                nz,idx,coef=t.getafefrow(afe)
                assert nz==1 and list(coef)==[1.] and t.getvarname(idx[0])==name and t.getafeg(afe)==0.
        assert matched==set(byname) and len(used_afes)==expected_afes
    result=dict(status="PASS_BASE_SOC_WR_MPS_TO_EXACT_STORED_LORENTZ_CONES",
                reviewer="/root/qa_week",operator_identity="t^2 - sum(x_i^2) >= 0 with t>=0 is t>=norm(x).",
                original_mps_sha256=sha(original),actual_binary_mosek_task_sha256=sha(final),ledger_sha256=sha(ledger_file),
                source_to_actual_cones_by_dimension=dict(counts),original_factor_nonnegative_and_rhs_checked=True,
                all_expected_AFE_coordinates_and_zero_offsets_checked=expected_afes,unchanged_attributes=before,
                reviewer_code_sha256=sha(Path(__file__).resolve()))
    destination=RUN / "independent_base_soc_cone_review.json"
    with destination.open("x",encoding="utf-8") as stream:
        json.dump(result,stream,indent=2)
        stream.write("\n")
    print(sha(destination),result)


if __name__=="__main__":
    review()
