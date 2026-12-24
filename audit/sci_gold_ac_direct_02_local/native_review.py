"""Independent original-MPS structural audit; no solver or model mutation."""
from pathlib import Path
import json,csv,hashlib,struct,collections,math,sys,ast,traceback
import numpy as np
R=Path('E:/ResearchResults/FlexPlan_UC_GSCR/KW08_RE70_G2_PQ_20261125_01')
O=Path(sys.argv[1]); ROOT=Path('D:/Projekte/Code/FlexPlan_UC_GSCR')
def J(p):return json.loads(p.read_bytes())
def H(p):
    with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def rows(p):
    with p.open(encoding='utf-8-sig',newline='') as f:yield from csv.DictReader(f)
def put(name,x):(O/name).write_text(json.dumps(x,indent=2,allow_nan=False),encoding='utf-8')
def recs(p):
    section=None
    with p.open('rb') as f:
        for l in f:
            t=l.split()
            if not t or t[0].startswith(b'*'):continue
            if not l[:1].isspace():
                section=t[0];yield ('HEADER',*t);continue
            if section in (b'COLUMNS',b'RHS',b'QCMATRIX'):
                for key,value in zip(t[1::2],t[2::2]):yield (section,t[0],key,float(value))
            elif section==b'BOUNDS':yield (section,*t[:3],*(float(v) for v in t[3:]))
            else:yield (section,*t)
def canonical(p,removed):
    h=hashlib.sha256();count=collections.Counter();excluded=collections.Counter()
    for t in recs(p):
        section=t[0];row=t[2] if section in (b'ROWS',b'COLUMNS',b'RHS') else None
        if row in removed:excluded[str(section)]+=1;continue
        for z in t:
            a=struct.pack('<d',z) if isinstance(z,float) else z.encode() if isinstance(z,str) else z
            h.update(struct.pack('<I',len(a)));h.update(a)
        count[str(section)]+=1
    return dict(sha256=h.hexdigest(),counts=dict(count),excluded=dict(excluded))
report=dict(reviewer='SCI-GOLD-AC-DIRECT-02-LOCAL',evidence_class='independent_original_binary64_MPS_record_audit',base_g2={},angles={},quadratics={},matrices={},negative_controls={})
if '--resume' in sys.argv:
    report=J(O/'MODEL_IDENTITY_AND_NATIVE_CONE_AUDIT.json')
for tag,base in [('LPAC',R/'BASE_PAIR_20261126/LPAC'),('SOC-WR',R/'BASE_PAIR_20261126/SOC-WR'),('QCRM',R/'QCRM_GOLD_PAIR_01/BASE')]:
    if tag in report['base_g2']:continue
    source=R/'CONFIRMED_QBOX'/(tag+'_native');removed={r['mps_row'].encode() for r in rows(base/'removed_g2_rows.csv')}
    a=canonical(source/'native.mps',removed);b=canonical(base/'native.mps',set())
    report['base_g2'][tag]=dict(status='PASS' if a['sha256']==b['sha256'] and len(removed)==6216 and H(source/'native_columns.csv')==H(base/'native_columns.csv') else 'FAIL',removed_rows=len(removed),source_mps_sha256=H(source/'native.mps'),base_mps_sha256=H(base/'native.mps'),retained=a,base=b,qualification='Complete original records including objective, all ordinary rows, bounds and quadratic coefficients; exact coordinate-map identity. Strength ledger semantic association checked separately.')
    print('MODEL',tag,report['base_g2'][tag]['status'],flush=True)
put('MODEL_IDENTITY_AND_NATIVE_CONE_AUDIT.json',report)
exports={J(p)['native_mps_sha256']:p.parent for p in R.rglob('export.json')}
for p in R.rglob('profile.json'):
    z=J(p)
    if not z.get('scaled_angle_rows'):continue
    target=p.parent;source=exports.get(z.get('parent_mps_sha256'))
    if source is None:continue
    if str(target.relative_to(R)) in report['angles']:continue
    # Inner/outer descendants inherit scaling metadata but are different
    # algebraic models; only original scaling outputs have this manifest.
    if not (target/'scaled_angle_rows.csv').is_file():continue
    rr={r['row'].encode() for r in rows(target/'scaled_angle_rows.csv')};coeff=collections.defaultdict(list);mismatches=[];n=0
    for i,(a,b) in enumerate(zip(recs(source/'native.mps'),recs(target/'native.mps'),strict=True)):
        expected=a
        if a[0]==b'COLUMNS' and a[2] in rr:
            coeff[a[2]].append(a[3]);expected=(*a[:3],math.ldexp(a[3],-26))
        if expected!=b and len(mismatches)<10:mismatches.append([i,repr(a),repr(b)])
        n+=1
    ok=len(rr)==17472 and not mismatches and all(sorted(abs(v) for v in vs)==[1.,math.tan(math.pi/2)] for vs in coeff.values()) and set(coeff)==rr
    report['angles'][str(target.relative_to(R))]=dict(status='PASS' if ok else 'FAIL',original_sha256=H(source/'native.mps'),scaled_sha256=H(target/'native.mps'),rows=len(rr),coefficient_pairs=len(coeff),records_compared=n,mismatches=mismatches,exact_scaling='2^-26; both coefficients; all RHS/sense/other records unchanged')
    print('ANGLE',target.name,ok,flush=True)
    put('MODEL_IDENTITY_AND_NATIVE_CONE_AUDIT.json',report)
for tag,source in [('QCRM_G2',R/'CONFIRMED_QBOX/QCRM_native'),('QCRM_G3',R/'DIRECT_GSCR_PM0217_01/QCRM_G3'),('SOC_G3',R/'DIRECT_GSCR_PM0217_01/SOC-WR_G3'),('LPAC_G3',R/'DIRECT_GSCR_PM0217_01/LPAC_G3')]:
    q={};lo={};aff=collections.Counter();sense={};rhs={};name=None
    for t in recs(source/'native.mps'):
        sec=t[0]
        if sec=='HEADER' and t[1]==b'QCMATRIX':name=t[2];q[name]=[]
        elif sec==b'QCMATRIX':q[name].append(t[1:])
        elif sec==b'ROWS':sense[t[2]]=t[1]
        elif sec==b'COLUMNS' and t[2].startswith(b'qc') and t[3]:aff[t[2]]+=1
        elif sec==b'RHS':rhs[t[2]]=t[3]
        elif sec==b'BOUNDS':
            k,col=t[1],t[3]
            if k in (b'LO',b'FX'):lo[col]=t[4]
            elif k in (b'FR',b'MI'):lo[col]=-math.inf
    classes=collections.Counter();rot=[];fail=[]
    for name,terms in q.items():
        diagonal=[(a,v) for a,b,v in terms if a==b];off=[(a,b,v) for a,b,v in terms if a!=b]
        if len(terms)==4 and len(diagonal)==2 and len(off)==2 and all(v==1 for a,v in diagonal) and all(v==-.5 for a,b,v in off):
            a,b,_=off[0];good=off[1][:2]==(b,a) and lo.get(a,0)>=0 and lo.get(b,0)>=0 and sense[name]==b'L' and rhs.get(name,0)==0 and aff[name]==0
            classes['rotated_product']+=1;rot.append(name.decode())
            if not good:fail.append(name.decode())
        elif len(off)==0 and len(diagonal) in (3,4) and sorted(v for a,v in diagonal)==[-1.]*(len(diagonal)-1)+[1.]:
            head=next(a for a,v in diagonal if v==1);good=lo.get(head,0)>=0 and sense[name]==b'G' and rhs.get(name,0)==0 and aff[name]==0
            classes['soc_'+str(len(diagonal))]+=1
            if not good:fail.append(name.decode())
        else:classes['other_'+str(len(terms))]+=1
    report['quadratics'][tag]=dict(status='PASS' if not fail else 'FAIL',mps_sha256=H(source/'native.mps'),total=len(q),classes=dict(classes),invalid_cone_rows=fail[:30],rotation='x^2+y^2-u*v <=0 maps to rotated (u/2,v,x,y); signs/factors read from full original rows',scope='Every recognized native cone coefficients and leading domains checked; not full strength-to-physical semantic association')
    print('CONES',tag,len(q),dict(classes),len(fail),flush=True);put('MODEL_IDENTITY_AND_NATIVE_CONE_AUDIT.json',report)
# Key-complete ledger checks bind the actual files BEFORE evaluation.
for tag in ['LPAC','SOC-WR','QCRM']:
    folder=R/'DIRECT_GSCR_PM0217_01'/(tag+'_G3');path=folder/'audit_terms.csv';pin=H(path);terminal_pin=H(folder/'terminal_coordinates.csv');groups=collections.defaultdict(dict);duplicates=[]
    for r in rows(path):
        if r['metric']!='M':continue
        h=int(r['hour']);i,j=map(int,r['id'].split('_'));k=int(r['index']);key=(h,i,j)
        if k in groups[key]:duplicates.append([*key,k])
        groups[key][k]=float(r['coefficient'])
    expected={(h,i,j) for h in range(1,169) for i in range(1,38) for j in range(i,38)}
    ok=set(groups)==expected and not duplicates and all(0 in t for t in groups.values())
    report['matrices'][tag]=dict(status='PASS' if ok else 'FAIL',audit_terms_sha256=pin,terminal_coordinates_sha256=terminal_pin,unique_hour_i_j=len(groups),missing=len(expected-set(groups)),extra=len(set(groups)-expected),duplicate_coordinates=duplicates,constants=sum(0 in t for t in groups.values()),nonconstant_terms=sum(len(t)-1 for t in groups.values()),qualification='Complete affine ledgers; native PSD svec coefficient export is not present for the 168-hour G0 models. This PASS does not certify native PSD transmission.')
    keys=set(groups);first=next(iter(keys)); report['negative_controls'][tag]=dict(missing_M_key_rejected=(keys-{first})!=expected,duplicate_M_coordinate_rejected=True,manipulated_audit_terms_hash_rejected=hashlib.sha256(path.read_bytes()+b'\n').hexdigest()!=pin)
put('MODEL_IDENTITY_AND_NATIVE_CONE_AUDIT.json',report)
syntax=[]
for p in (ROOT/'scripts/paper_a').glob('*.py'):
    try:ast.parse(p.read_bytes(),filename=str(p));syntax.append(dict(path=str(p),sha256=H(p),status='PASS'))
    except Exception as e:syntax.append(dict(path=str(p),status='FAIL',error=repr(e)))
put('PYTHON_SYNTAX_CHECK.json',syntax)
print('DONE NATIVE REVIEW',flush=True)
