"""Re-execute inspected archived arithmetic with an enforced output boundary.

These are explicitly classed as reused-verifier replays, not new independent
algorithms. The separate native review supplies independent cross-checks.
"""
import sys, os, json, importlib.util, traceback, hashlib, re, difflib
from pathlib import Path
ARCH=Path('E:/ResearchResults/FlexPlan_UC_GSCR/KW08_RE70_G2_PQ_20261125_01')
OUT=Path(sys.argv[1]).resolve(); mode=sys.argv[2]
sys.dont_write_bytecode=True
sys.path[:0]=[str(ARCH/'G0_EIGEN_CUTS_20261127_01'),str(ARCH/'GOLD_PAIR_20261126_01'),str(ARCH/'BASE_PAIR_20261126')]
def guard(event,args):
    if event=='open':
        p,m,flags=args
        if isinstance(p,(str,bytes,os.PathLike)) and ((isinstance(m,str) and any(c in m for c in 'wax+')) or flags & (os.O_WRONLY|os.O_RDWR|os.O_CREAT|os.O_TRUNC)):
            if not Path(p).resolve().is_relative_to(OUT):raise PermissionError('Review prohibits write outside output: '+str(p))
    if event in ('os.remove','os.rename','os.rmdir','os.mkdir'):
        if not Path(args[0]).resolve().is_relative_to(OUT):raise PermissionError('Review prohibits mutation: '+str(args[0]))
sys.addaudithook(guard)
dest=OUT/('reused_'+mode);dest.mkdir(exist_ok=True)
def load(name,p):
    s=importlib.util.spec_from_file_location(name,p);m=importlib.util.module_from_spec(s);s.loader.exec_module(m);return m
task=''
def save(p,record):
    p=Path(p); target=dest/task/p.name
    target.parent.mkdir(parents=True,exist_ok=True)
    target.write_text(json.dumps(record,indent=2,allow_nan=False),encoding='utf-8')
    print('SAVED',target,flush=True)
def run(label,fun):
    global task
    task=label;print('BEGIN',label,flush=True)
    try:fun()
    except Exception as e:
        save(Path('ERROR.json'),dict(status='FAIL_TO_REPLAY',error=repr(e),traceback=traceback.format_exc()));traceback.print_exc()
    print('END',label,flush=True)
g=ARCH/'G0_EIGEN_CUTS_20261127_01'
if mode in ('lower','lower_original_runtime'):
    m=load('dual_review',ARCH/'GOLD_PAIR_20261126_01/independent_outer_dual.py');m.store=save
    for tag,alias in [('LPAC_BASE_outer','LPAC_BASE_outer_dual'),('SOC_BASE_outer',None),('LPAC_G2_outer',None),('SOC_G2_outer',None)]:
        run(tag,lambda tag=tag,alias=alias:m.main(tag,False,alias))
    a=load('adaptive_review',g/'g0_adaptive_dual.py');a.W=save
    run('LPAC_G0',lambda:a.run('LPAC',1))
    b=load('boxdiag_review',g/'g0_psd_dual_boxdiag.py');b.W=save
    run('SOC_G0',lambda:b.go('SOC'))
elif mode=='points':
    jobs=[('LPAC_G0','LPAC',g/'LPAC/gfm_reclassification','G0'),('SOC_G0','SOC',g/'SOC/direct_sdp_pilot_local_polish','G0'),('LPAC_BASE','LPAC',ARCH/'GOLD_PAIR_20261126_01/LPAC_BASE_polished','BASE'),('LPAC_G2','LPAC',ARCH/'GOLD_PAIR_20261126_01/LPAC_G2_polished','G2'),('SOC_BASE','SOC',ARCH/'GOLD_PAIR_20261126_01/SOC_BASE_mix','BASE'),('SOC_G2','SOC',ARCH/'GOLD_PAIR_20261126_01/SOC_G2_polished','G2'),('QCRM_G0','QCRM',ARCH/'QCRM_G0_WITNESS_20261127_01/nominal_g2_cost','G0'),('QCRM_BASE','QCRM',ARCH/'QCRM_G0_WITNESS_20261127_01/nominal_g2_cost','BASE'),('QCRM_G2','QCRM',ARCH/'QCRM_G0_WITNESS_20261127_01/nominal_g2_cost','G2')]
    for name,tag,folder,method in jobs:
        m=load('point_'+name,g/'g0_point_lifted_dyadic.py');m.W=save
        def point():
            sys.argv=['review',tag,str(folder),method];m.main()
        run(name,point)
elif mode=='matrix':
    m=load('matrix_review',g/'g0_original_point_matrix.py');m.W=save
    for tag,folder in [('LPAC',g/'LPAC/gfm_reclassification'),('SOC',g/'SOC/direct_sdp_pilot_local_polish'),('QCRM',ARCH/'QCRM_G0_WITNESS_20261127_01/nominal_g2_cost')]:
        def matrix():
            sys.argv=['review',tag,str(folder)];m.run(tag)
        run(tag,matrix)
elif mode=='strength':
    m=load('strength_review',g/'g3_physical_extension_islands.py');m.W=save;m.D=dest
    c=load('ordinary_review',g/'g3_ordinary_canonical.py');c.W=save;c.D=dest
    for tag in ['LPAC','SOC','QCRM']:
        run(tag,lambda tag=tag:m.go(tag))
        run(tag,lambda tag=tag:c.go(tag))
elif mode=='g3point':
    sys.path.insert(0,str(Path('D:/Projekte/Code/FlexPlan_UC_GSCR/scripts/paper_a')))
    m=load('g3_point_review',Path('D:/Projekte/Code/FlexPlan_UC_GSCR/scripts/paper_a/replay_direct_ac.py'))
    original_open=Path.open; substitute=None
    source=ARCH/'DIRECT_GSCR_PM0217_01/LPAC_G3';solved=ARCH/'DIRECT_GSCR_PM0217_01/LPAC_G3_solve'
    def redirected(p,mode='r',*args,**kwargs):
        if p==solved/'original_gscr_replay.json' and any(c in mode for c in 'xw'):
            target=dest/task/'original_gscr_replay.json';target.parent.mkdir(exist_ok=True,parents=True)
            return original_open(target,mode,*args,**kwargs)
        if substitute is not None and p==source/'audit_terms.csv':return original_open(substitute,mode,*args,**kwargs)
        return original_open(p,mode,*args,**kwargs)
    Path.open=redirected
    run('baseline',lambda:m.replay(ARCH,source,solved))
    # Controlled read substitution changes actual audit bytes seen by BOTH
    # evaluator and digest, while every original file remains untouched.
    altered=dest/'tampered_audit_terms.csv'
    with original_open(source/'audit_terms.csv','r',encoding='utf-8') as inp, original_open(altered,'w',encoding='utf-8') as out:
        changed=False
        for line in inp:
            fields=line.strip().split(',')
            if not changed and fields[0]=='M' and fields[3]=='0' and float(fields[4])!=0:
                fields[4]=repr(float(fields[4])+.001);line=','.join(fields)+'\n';changed=True
            out.write(line)
    assert changed
    substitute=altered
    run('tampered_terms_negative_control',lambda:m.replay(ARCH,source,solved))
    Path.open=original_open
elif mode in ('soc_stage','soc_stage_retry'):
    (dest/'SOC').mkdir(exist_ok=True)
    a=load('soc_domain_review',g/'g0_dual_domain.py');a.W=save;a.D=dest
    run('SOC',lambda:a.data('SOC'))
    b=load('soc_box_review',g/'g0_psd_dual_boxdiag.py');b.W=save;b.D=dest
    run('SOC',lambda:b.go('SOC'))
elif mode=='outer_math':
    m=load('outer_math_review',ARCH/'GOLD_PAIR_20261126_01/independent_outer_math.py');m.dump=save
    for tag in ['LPAC_BASE_outer','SOC_BASE_outer','LPAC_G2_outer','SOC_G2_outer']:
        run(tag,lambda tag=tag:m.inspect(tag))
elif mode=='qcrm_strength':
    original=(g/'g3_physical_extension_islands.py').read_text()
    start=original.index(' for row,(head,tail) in bridge.items():')
    end=original.index(' assert len(qvars)==17472',start)
    replacement=''' for row,(head,tail) in bridge.items():
  assert len(colrows[head])==1 and not ab[head]
  hr,=colrows[head];hd=affine[hr];assert len(hd)==3 and ss[hr]==b'E' and hd[head]==-1 and rv.get(hr,0)==0
  q1,=[c for c,v in hd.items() if c!=head and v==a/2]
  q2,=[c for c,v in hd.items() if c!=head and v==a]
  t,=[c for c in tail if len(affine[next(iter(colrows[c]))])==3]
  w,=[c for c in tail if c!=t]
  tr,=colrows[t];wr,=colrows[w]
  assert affine[tr]=={q1:a/2,q2:-a,t:F(-1)} and ss[tr]==b'E' and rv.get(tr,0)==0
  assert affine[wr]=={w:F(-1)} and ss[wr]==b'E'
  assert set(ab[t])==set(ab[w])=={b'FR'} and q1 not in qvars and q2 not in qvars
  qvars.update([q1,q2]);pairs[row]=(q1,q2,-rv.get(wr,0))
'''
    patched=original[:start]+replacement+original[end:]
    patched=patched.replace("status='EXACT_PHYSICAL_G0_TO_NATIVE_G3_STRENGTH_EXTENSION'","status='EXACT_QCRM_G3_COEFFICIENT_BINDING_WITH_ROUNDED_BRIDGE'")
    patched=re.sub(r"scope='Strength block only[^']*'", "scope='All QCRM native allocations, bridges, node rows and original M entries bound. The native bridge has head=a*(q1/2+q2), tail=a*(q1/2-q2); thus 2*a^2*q1*q2 >= Mij^2. Since 2*a^2<1, this finite bridge is slightly stronger than the ideal exact rotated cone. No exact G0-to-native-G3 inclusion is asserted.'",patched)
    checker=dest/'qcrm_g3_strength_checker.py';checker.write_text(patched,encoding='utf-8')
    (dest/'QA_ONLY_PATCH.diff').write_text(''.join(difflib.unified_diff(original.splitlines(True),patched.splitlines(True),fromfile='archived_checker',tofile='review_only_checker')),encoding='utf-8')
    m=load('qcrm_strength_review',checker);m.W=save;m.D=dest
    c=load('qcrm_ordinary_review',g/'g3_ordinary_canonical.py');c.W=save;c.D=dest
    run('QCRM',lambda:m.go('QCRM'))
    run('QCRM',lambda:c.go('QCRM'))
