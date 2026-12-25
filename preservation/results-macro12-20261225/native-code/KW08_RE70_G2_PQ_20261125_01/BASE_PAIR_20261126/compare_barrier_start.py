"""Controlled LPAC BASE presolve/scaling contrasts. No candidate used as a result."""
import ctypes as ct
import hashlib
import json
import os
from pathlib import Path
import re
import sys

root = Path(__file__).resolve().parent
out = root / "barrier_diagnostics"
out.mkdir(exist_ok=False)
def digest(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f,"sha256").hexdigest()
src = root / "LPAC"
exp = json.loads((src / "export.json").read_bytes())
mps = src / "native.mps"
assert digest(mps) == exp["native_mps_sha256"]
dll = ct.WinDLL(exp["solver_library"])
def call(name,*args):
    code = getattr(dll,name)(*args)
    if code:
        raise RuntimeError(name,code)
def real(model,key):
    v = ct.c_double()
    call("GRBgetdblattr",model,key.encode(),ct.byref(v))
    return v.value
def integer(model,key):
    v = ct.c_int()
    call("GRBgetintattr",model,key.encode(),ct.byref(v))
    return v.value
def stats(m):
    return dict(**{k:real(m,k) for k in ("MinCoeff","MaxCoeff","MinRHS","MaxRHS","MinBound","MaxBound")},
                **{k:integer(m,k) for k in ("NumVars","NumConstrs","NumQConstrs")})
for aggregate, scale in [(1,2),(0,2),(1,-1),(0,-1)]:
    label = f"aggregate{aggregate}_scale{scale}"
    log = out / (label+".log")
    receipt = dict(factorial_case=label,aggregate=aggregate,scale_flag=scale,threads=4,
        numeric_focus=2,seed=1,bar_homogeneous=1,bar_iter_limit=5,bar_qcp_tol=1e-8,
        mps_sha256=exp["native_mps_sha256"],diagnostic_only=True)
    env, model, pre = ct.c_void_p(),ct.c_void_p(),ct.c_void_p()
    call("GRBemptyenv",ct.byref(env))
    try:
        for key,val in ((b"Aggregate",aggregate),(b"ScaleFlag",scale),(b"NumericFocus",2),
                        (b"Threads",4),(b"Seed",1),(b"BarHomogeneous",1),(b"BarIterLimit",5)):
            call("GRBsetintparam",env,key,val)
        call("GRBsetdblparam",env,b"BarQCPConvTol",ct.c_double(1e-8))
        call("GRBsetstrparam",env,b"LogFile",os.fsencode(log))
        call("GRBstartenv",env)
        call("GRBreadmodel",env,os.fsencode(mps),ct.byref(model))
        receipt["original"]=stats(model)
        call("GRBpresolvemodel",model,ct.byref(pre))
        receipt["explicit_presolve"]=stats(pre)
        dll.GRBfreemodel(pre)
        pre=ct.c_void_p()
        call("GRBoptimize",model)
        receipt["native_status"]=integer(model,"Status")
    finally:
        if pre: dll.GRBfreemodel(pre)
        if model: dll.GRBfreemodel(model)
        dll.GRBfreeenv(env)
    lines=[]
    for line in log.read_text(errors="replace").splitlines():
        fields=line.split()
        if len(fields)==7 and fields[0].isdigit() and fields[-1].endswith("s"):
            lines.append(dict(iteration=int(fields[0]),primal_residual=float(fields[3]),
                       dual_residual=float(fields[4]),complementarity=float(fields[5])))
    receipt["printed_iterations"]=lines
    receipt["log_sha256"]=digest(log)
    (out/(label+".json")).write_text(json.dumps(receipt,indent=2),encoding="utf-8")
