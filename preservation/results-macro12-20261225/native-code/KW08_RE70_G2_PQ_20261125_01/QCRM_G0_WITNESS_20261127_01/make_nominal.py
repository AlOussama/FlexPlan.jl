import collections,csv,hashlib,json,math,shutil
from pathlib import Path
here=Path(__file__).resolve().parent; r=here.parent;src=r/'QCRM_GOLD_PAIR_01/G2_scaled';out=here/'nominal_angle_relaxation_model';out.mkdir(exist_ok=False)
def h(p):
 with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
meta=json.loads((src/'export.json').read_bytes());prof=json.loads((src/'profile.json').read_bytes());assert meta['native_mps_sha256']==h(src/'native.mps')
g={row['mps_row'].encode():False for row in csv.DictReader((r/'QCRM_GOLD_PAIR_01/BASE/removed_g2_rows.csv').open())}
angle={row['row'].encode():[] for row in csv.DictReader((src/'scaled_angle_rows.csv').open())}
aff={};fix={};rhs={};sq={};qs=set();circles=[];sec=b'';rec=[]
columns=collections.defaultdict(list);planes=[]
def add(terms,lim):
 row=('H'+str(len(planes))).encode();planes.append((row,lim))
 for v,c in terms:
  columns[v].append((row,float(c)))
def handle(row,rec):
 if row in aff:
  assert len(rec)==1 and rec[0][0]==rec[0][1]
  v=rec[0][0];w=aff[row]
  if float(rec[0][2])==-1:fix[v]=1.;fix[w]=1.
  else:assert float(rec[0][2])>0;fix[v]=0.;add([(w,1)],1.)
 elif len(rec)==2:
  assert all(q[0]==q[1] and float(q[2])==1 for q in rec)
  circles.append(([rec[0][0],rec[1][0]],math.sqrt(rhs[row])))
 else:assert len(rec)==4
with (src/'native.mps').open('rb') as f:
 for line in f:
  k=line.split()
  if not line.startswith(b' '):
   if sec==b'QCMATRIX':handle(row,rec)
   sec=k[0];rec=[]
   if sec==b'QCMATRIX':row=k[1]
  elif sec==b'ROWS' and k[1].startswith(b'qc'):qs.add(k[1])
  elif sec==b'COLUMNS':
   if k[1] in angle:angle[k[1]].append((k[0],float(k[2])))
   elif k[1] in qs:assert float(k[2])==1.;aff[k[1]]=k[0]
  elif sec==b'RHS' and k[1] in qs:rhs[k[1]]=float(k[2])
  elif sec==b'QCMATRIX':rec.append(k)
assert len(circles)==17472 and len(fix)==21168
pairs={tuple(sorted(entries,key=lambda q:-abs(q[1]))[j][0] for j in (0,1)) for entries in angle.values()}
assert len(pairs)==8736 and all(len(e)==2 for e in angle.values())
grid=[-math.pi/2,-.9,-.55,-.32,-.18,-.095,-.045,-.020,-.008,0.,.008,.020,.045,.095,.18,.32,.55,.9,math.pi/2]
for wr,wi in pairs:
 add([(wr,-1.)],-.8)
 for a,b in zip(grid,grid[1:]):
  mid=(a+b)/2
  add([(wr,math.cos(mid)),(wi,math.sin(mid))],math.cos((b-a)/2)-1e-10)
for (p,q),radius in circles:
 for k in range(8):
  ang=(k+.5)*math.tau/8
  add([(p,math.cos(ang)),(q,math.sin(ang))],radius*math.cos(math.pi/8)-1e-9)
with (src/'native.mps').open('rb') as f,(out/'native.mps').open('xb') as wrt:
 for line in f:
  if not line.startswith(b' '):
   sec=line.split()[0]
   if sec==b'COLUMNS':
    for name,limit in planes:wrt.write(b' L  '+name+b'\n')
   elif sec==b'BOUNDS':
    for name,limit in planes:wrt.write(b'    RHS1 '+name+b'  '+repr(limit).encode()+b'\n')
    for name,seen in g.items():
     if not seen:wrt.write(b'    RHS1 '+name+b'  0.0001\n')
   elif sec==b'QCMATRIX':
    for name,value in sorted(fix.items()):
     wrt.write(b' FX BND1 '+name+b' '+repr(value).encode()+b'\n')
    wrt.write(b'ENDATA\n');break
  else:
   k=line.split();name=k[1]
   if sec==b'COLUMNS':
    for rid,c in columns.pop(k[0],[]):wrt.write(b'    '+k[0]+b' '+rid+b' '+repr(c).encode()+b'\n')
   if sec in (b'ROWS',b'COLUMNS',b'RHS') and name in qs:continue
   if sec==b'BOUNDS' and k[2] in fix:continue
   if sec==b'RHS' and name in g:
    assert not g[name];g[name]=True;line=b'    RHS1 '+name+b' '+repr(float(k[2])+.0001).encode()+b'\n'
   elif sec==b'RHS' and abs(float(k[2])-.7*meta['demand_MWh'])<1e-5:
    line=b'    RHS1 '+name+b' '+repr(float(k[2])+.5).encode()+b'\n'
  wrt.write(line)
assert not columns
shutil.copyfile(src/'native_columns.csv',out/'native_columns.csv')
prof.update(search_method='nominal vm/w and zero angle difference; other QCRM lifted coordinates free in feasible-search polygons; original-MPS replay required',source_export_sha256=meta['native_mps_sha256'],strength_search_margin_pu=.0001,strength_method='G2',original_g2_rows=len(g),voltage_pairs=len(pairs),thermal_circles=len(circles),search_rows=len(planes),fixed_columns=len(fix))
(out/'profile.json').write_text(json.dumps(prof,indent=2));meta.update(profile_sha256=h(out/'profile.json'),native_mps_sha256=h(out/'native.mps'))
(out/'export.json').write_text(json.dumps(meta,indent=2));print('prepared',len(planes),meta['native_mps_sha256'])
