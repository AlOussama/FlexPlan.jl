from pathlib import Path
import json,collections,sys
R=Path('E:/ResearchResults/FlexPlan_UC_GSCR/KW08_RE70_G2_PQ_20261125_01/DIRECT_GSCR_PM0217_01/QCRM_G3')
n=json.loads((R/'export.json').read_bytes())['variables'];q={};section=None;name=None
with (R/'native.mps').open('rb') as f:
    for line in f:
        t=line.split()
        if not line[:1].isspace():
            section=t[0]
            if section==b'QCMATRIX':name=t[1];q[name]=[]
        elif section==b'QCMATRIX':q[name].append((t[0],t[1],float(t[2])))
selected={r:a for r,a in q.items() if any(int(j[1:])>=n-26208 for j,k,v in a)}
heads={j for a in selected.values() for j,k,v in a if j==k and v==1}
support=collections.defaultdict(list);bounds=collections.defaultdict(list)
with (R/'native.mps').open('rb') as f:
    for line in f:
        t=line.split()
        if not line[:1].isspace():section=t[0]
        elif section==b'COLUMNS' and t[0] in heads:support[t[0]].append([v.decode() for v in t[1:]])
        elif section==b'BOUNDS' and t[2] in heads:bounds[t[2]].append([v.decode() for v in t])
out=dict(candidate_cones=len(selected),heads=len(heads),support_count_distribution=dict(collections.Counter(len(support[h]) for h in heads)),bound_kind_distribution=dict(collections.Counter(str(bounds[h]) for h in heads)),examples=[dict(head=h.decode(),support=support[h],bounds=bounds[h]) for h in sorted(heads) if len(support[h])!=2 or bounds[h]][:15])
Path(sys.argv[1]).write_text(json.dumps(out,indent=2));print(json.dumps(out,indent=2))
