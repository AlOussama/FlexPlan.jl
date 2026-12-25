"""Evaluate exact binary64 signed native angle rows for current SOC candidates."""
from collections import defaultdict
from fractions import Fraction as Q
from pathlib import Path
import math,sys,numpy as np
from independent_gold import B,G,reference,rows,read,sha,write
for name in sys.argv[1:]:
    out=G/name;form,mode,_,m=reference(name)
    f=out/'independent_original_angles.json'
    if f.is_file() or not (out/'native_primal.npy').is_file():continue
    vec=np.load(out/'native_primal.npy')
    manifest=(G/'SOC_G2_model' if mode=='G2' else B/'SOC-WR_angle_scaled')/'scaled_angle_rows.csv'
    senses={d['row'].encode():d['sense'] for d in rows(manifest)};assert len(senses)==17472
    values=defaultdict(list);p=m/'native.mps'
    with p.open('rb') as st:
        for line in st:
            if not line.startswith(b' '):
                sec=line.split()[0]
                if sec==b'BOUNDS':break
            elif sec in (b'ROWS',b'COLUMNS',b'RHS'):
                v=line.split()
                if v[1] not in senses:continue
                if sec==b'ROWS':assert v[0].decode()==senses[v[1]]
                if sec==b'RHS':assert float(v[2])==0.
                if sec==b'COLUMNS':values[v[1]].append((int(v[0][1:]),float(v[2])))
    worst=None;cnt=0
    for row,cs in values.items():
        assert sorted(abs(c) for j,c in cs)==[1.,math.tan(math.pi/2)]
        sign=1 if senses[row]=='G' else -1
        v=sign*sum((Q(float(vec[j]))*Q(c) for j,c in cs),Q())
        cnt+=int(v<0)
        if worst is None or v<worst[0]:worst=(v,row.decode())
    assert len(values)==17472
    val,row=worst
    write(f,dict(verified_rows=17472,negative_original_rows=cnt,minimum_exact_margin=float(val),minimum_row=row,exact_numerator=str(val.numerator),exact_denominator=str(val.denominator),source_matrix_sha256=sha(p),native_primal_sha256=sha(out/'native_primal.npy'),programme_sha256=sha(Path(__file__))))

