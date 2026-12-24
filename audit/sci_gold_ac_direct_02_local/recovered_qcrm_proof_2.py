from pathlib import Path
import csv,json,hashlib,collections
r=Path('E:/ResearchResults/FlexPlan_UC_GSCR/KW08_RE70_G2_PQ_20261125_01')
keys=[]
for form,src,dst in [('SOC','CONFIRMED_QBOX/SOC-WR_native','BASE_PAIR_20261126/SOC-WR'),('QCRM','CONFIRMED_QBOX/QCRM_native','QCRM_GOLD_PAIR_01/BASE')]:
 p,q=r/src,r/dst
 with (q/'removed_g2_rows.csv').open() as fd:rows=list(csv.DictReader(fd))
 st={z['mps_row'].encode() for z in rows};keys.append([(z['hour'],z['id']) for z in rows]);assert len(st)==6216
 h=hashlib.sha256();h0=hashlib.sha256();count=collections.Counter()
 with (p/'native.mps').open('rb') as fd:
  for l in fd:
   h0.update(l)
   if not l[:1].isspace():section=l.split()[0]
   elif section in (b'ROWS',b'RHS',b'COLUMNS'):
    x=l.split()
    if x[1] in st:
     assert len(x)<=3;count[section]+=1;continue
    assert not set(x[3::2])&st
   h.update(l)
 with (q/'native.mps').open('rb') as fd:d=hashlib.file_digest(fd,'sha256').hexdigest()
 assert h.hexdigest()==d and h0.hexdigest()==json.loads((p/'export.json').read_bytes())['native_mps_sha256']
 print(form,h0.hexdigest(),d,count,flush=True)
assert keys[0]==keys[1] and set(keys[0])=={(str(h),str(i)) for h in range(1,169) for i in range(1,38)}
