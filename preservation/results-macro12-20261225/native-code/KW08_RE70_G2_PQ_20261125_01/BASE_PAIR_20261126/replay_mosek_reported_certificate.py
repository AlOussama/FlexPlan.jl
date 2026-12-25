import hashlib,json,os
from pathlib import Path
import numpy as np
dlls=os.add_dll_directory(os.environ["PAPER_A_MOSEK_BIN"])
import mosek
root=Path(__file__).resolve().parent
src=root/"SOC-WR_mosek_conic"/"native_cones.task.gz"
out=root/"SOC-WR_conic_certificate_replay"
out.mkdir(exist_ok=False)
def digest(p):
    with p.open("rb") as f: return hashlib.file_digest(f,"sha256").hexdigest()
assert digest(src)=="11a1c639800fd08c3ab70df3172fd564f62e3cd0b07c98213a6b197ed13a4ec0"
with mosek.Task() as t, (out/"mosek.log").open("x") as log:
    t.readdata(str(src))
    t.set_Stream(mosek.streamtype.log, lambda s:(log.write(s),log.flush()))
    assert t.getintparam(mosek.iparam.num_threads)==1
    response=t.optimize()
    t.solutionsummary(mosek.streamtype.log)
    s=mosek.soltype.itr
    status=t.getsolsta(s)
    r=dict(response=str(response),termination=str(status),prosta=str(t.getprosta(s)),source_sha256=digest(src),
           solution_info=dict(zip(("pobj","pviolcon","pviolvar","pviolbarvar","pviolcone","pviolitg",
                                   "dobj","dviolcon","dviolvar","dviolbarvar","dviolcone"),t.getsolutioninfo(s))))
    if status==mosek.solsta.prim_infeas_cer:
        data={k:np.asarray(getattr(t,"get"+k)(s)) for k in ("y","slc","suc","slx","sux","accdotys")}
        np.savez_compressed(out/"reported_certificate.npz",**data)
        r["ray_sha256"]=digest(out/"reported_certificate.npz")
        r["max_multiplier"]={k:float(np.max(np.abs(v))) for k,v in data.items()}
        # This also retains the complete native solution for independent replay.
        t.writetask(str(out/"postsolve.task.gz"))
        r["postsolve_sha256"]=digest(out/"postsolve.task.gz")
    (out/"outcome.json").write_text(json.dumps(r,indent=2,allow_nan=False),encoding="utf-8")
    print(r)
