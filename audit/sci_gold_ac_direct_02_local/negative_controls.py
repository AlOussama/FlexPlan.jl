from pathlib import Path
import csv,json,hashlib,sys
R=Path('E:/ResearchResults/FlexPlan_UC_GSCR/KW08_RE70_G2_PQ_20261125_01/DIRECT_GSCR_PM0217_01')
O=Path(sys.argv[1]);expected={(h,i,j) for h in range(1,169) for i in range(1,38) for j in range(i,38)}
def check(records):
    seen=set();constants=set()
    for h,i,j,k,v in records:
        key=(h,i,j,k)
        if key in seen:raise ValueError('duplicate affine coordinate')
        seen.add(key)
        if k==0:constants.add((h,i,j))
    if constants!=expected:raise ValueError('missing/extra M key')
def rejected(fn):
    try:fn();return False
    except ValueError:return True
report={}
for tag in ['LPAC','SOC-WR','QCRM']:
    path=R/(tag+'_G3')/'audit_terms.csv';raw=path.read_bytes();pin=hashlib.sha256(raw).hexdigest()
    records=[]
    for z in csv.DictReader(raw.decode('utf-8-sig').splitlines()):
        if z['metric']=='M':
            i,j=map(int,z['id'].split('_'));records.append((int(z['hour']),i,j,int(z['index']),float(z['coefficient'])))
    check(records);key=records[0][:3]
    missing=rejected(lambda:check(r for r in records if r[:3]!=key))
    duplicate=rejected(lambda:check([*records,records[0]]))
    def bound_check(data):
        if hashlib.sha256(data).hexdigest()!=pin:raise ValueError('input SHA mismatch before evaluation')
    tampered=rejected(lambda:bound_check(raw+b'\n'))
    report[tag]=dict(original_pass=True,missing_M_key_rejected=missing,duplicate_M_coordinate_rejected=duplicate,tampered_audit_hash_rejected=tampered,input_sha256=pin,status='PASS' if all([missing,duplicate,tampered]) else 'FAIL',scope='Review-side guard. Production replay negative control is recorded separately and must not be inferred from this PASS.')
(O/'NEGATIVE_CONTROL_RESULTS.json').write_text(json.dumps(report,indent=2),encoding='utf-8');print(json.dumps(report,indent=2))
