from pathlib import Path
import csv,json,hashlib,shutil
here=Path(__file__).resolve().parent;r=here.parent/'QCRM_GOLD_PAIR_01'
src=here.parent/'CONFIRMED_QBOX/QCRM_native';out=here/'flat_network_model';out.mkdir(exist_ok=False)
def h(p):
 with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
meta=json.loads((src/'export.json').read_bytes());prof=json.loads((src/'profile.json').read_bytes())
assert h(src/'native.mps')==meta['native_mps_sha256']
angle={row['row'].encode() for row in csv.DictReader((r/'G2_scaled/scaled_angle_rows.csv').open())};affine={};fixed={};rec=[]
def fix(col,value):
 assert fixed.setdefault(col,value)==value
def qc_uni(row,rec):
 if row not in affine:return
 assert len(rec)==1 and rec[0][0]==rec[0][1]
 v=rec[0][0]; w=affine[row]
 if float(rec[0][2])==-1: fix(v,1.);fix(w,1.)
 else: assert float(rec[0][2])>0;fix(v,0.);fix(w,1.)
row=None;sec=b''
with (src/'native.mps').open('rb') as f:
 for line in f:
  k=line.split()
  if not line.startswith(b' '):
   if sec==b'QCMATRIX':qc_uni(row,rec)
   rec=[];sec=k[0]
   if sec==b'QCMATRIX':row=k[1]
  elif sec==b'COLUMNS':
   if k[1] in angle:
    v=abs(float(k[2])); assert v>1e16 or v==1;fix(k[0],1. if v>1e16 else 0.)
   elif k[1].startswith(b'qc'):assert float(k[2])==1.;affine[k[1]]=k[0]
  elif sec==b'QCMATRIX':rec.append(k)
assert len(fixed)==2*14952+17472, len(fixed)
with (src/'native.mps').open('rb') as f,(out/'native.mps').open('xb') as g:
 for line in f:
  if not line.startswith(b' '):
   sec=line.split()[0]
   if sec==b'QCMATRIX':
    for col,v in sorted(fixed.items()):
     g.write(b' FX BND1 '+col+b'  '+repr(v).encode()+b'\n')
    g.write(b'ENDATA\n');break
  elif sec in (b'ROWS',b'COLUMNS',b'RHS'):
   k=line.split()
   if k[1].startswith(b'qc'):continue
   if sec==b'RHS' and abs(float(k[2])-.7*meta['demand_MWh'])<1e-5:
    line=b'    RHS1 '+k[1]+b'  '+repr(float(k[2])+0.5).encode()+b'\n'
  elif sec==b'BOUNDS' and line.split()[2] in fixed:continue
  g.write(line)
shutil.copyfile(src/'native_columns.csv',out/'native_columns.csv')
prof.update(search_method='fixed rank-one flat physical voltage, all original QCs independently replayed after recovery',fixed_columns=len(fixed),source_mps=meta['native_mps_sha256'])
(out/'profile.json').write_text(json.dumps(prof,indent=2))
meta.update(profile_sha256=h(out/'profile.json'),native_mps_sha256=h(out/'native.mps'))
(out/'export.json').write_text(json.dumps(meta,indent=2))
print('prepared',len(fixed),meta['native_mps_sha256'])
