from pathlib import Path
import csv,hashlib,json,shutil,math
from collections import defaultdict
import numpy as np
from scipy.optimize import brentq
D=Path(__file__).resolve().parent;R=D.parent
S=R/'CONFIRMED_QBOX/QCRM_native'; F=R/'QCRM_G0_WITNESS_20261127_01/flat_network_model'
guide=R/'QCRM_GOLD_PAIR_01/BASE_solve'
def sha(p):
 with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def J(p):return json.loads(p.read_bytes())
def rows(p):
 with p.open() as f:yield from csv.DictReader(f)
def header(k):return k.split()[0]
def run():
 out=D/'model';out.mkdir(exist_ok=False)
 meta=J(F/'export.json'); prof=J(F/'profile.json')
 assert sha(F/'native.mps')==meta['native_mps_sha256'];N=meta['variables']
 rawguide=guide/'native_primal.npy'
 assert sha(rawguide)==J(guide/'outcome.json')['native_primal_sha256']
 x=np.load(rawguide,allow_pickle=False)
 mp={int(v['index']):int(v['native']) for v in rows(S/'native_columns.csv')}
 hours=defaultdict(list)
 for z in rows(S/'terminal_coordinates.csv'):
  if z['type']=='branch':hours[int(z['hour'])].append((int(z['id']),int(z['end_bus']),int(z['p_index'])))
 starts={h:min(v[2] for v in a)-475 for h,a in hours.items()}
 for h,st in starts.items():
  assert all(mp[i]==mp[st]+i-st for i in range(st,st+683))
  assert [(bid,bus,pi-st) for bid,bus,pi in hours[h]]==[(bid,bus,pi-1) for bid,bus,pi in hours[1]]
 co=defaultdict(dict)
 with (S/'native.mps').open('rb') as f:
  for raw in f:
   k=raw.split()
   if not raw.startswith(b' '):sec=k[0]
   elif sec==b'COLUMNS':
    v=int(k[0][1:])
    if v>682:break
    if k[1].startswith(b'R'):co[k[1]][v]=float(k[2])
 cp=R/'CONFIRMED_QBOX/AC_CASE/case.json';assert sha(cp)==meta['case_sha256']
 case=J(cp)
 branch=case['nw']['1']['branch']
 assert all(case['nw'][str(h)]['branch']==branch for h in hours)
 pairs={}
 for bid,bus,pi in hours[1]:
  if pi>=528:continue
  b=branch[str(bid)]; assert b['f_bus']==bus and b['tap']==1 and b['shift']==0
  eq=[cs for cs in co.values() if pi-1 in cs and len(cs)==4 and any(111<=j<163 for j in cs)]
  assert len(eq)==1
  ix=next(j for j in eq[0] if 111<=j<163)-111
  assert math.isclose(eq[0][163+ix],(1/complex(b['br_r'],b['br_x'])).imag)
  pairs[ix]=b
 assert len(pairs)==52
 del case
 limits={}
 for ix,b in pairs.items():
  y=(1/complex(b['br_r'],b['br_x'])).conjugate()
  shf=complex(b['g_fr'],-b['b_fr']);sht=complex(b['g_to'],-b['b_to'])
  def loading(d):
   u=complex(math.cos(d),math.sin(d))
   return max(abs(shf+y*(1-u)),abs(sht+y*(1-u.conjugate())))
  cap=b['rate_a']*(1-1e-7)
  assert loading(0)<cap
  dlim=[]
  for sign,ma in [(-1,-b['angmin']),(1,b['angmax'])]:
   angle=ma if loading(sign*ma)<=cap else brentq(lambda a:loading(sign*a)-cap,0,ma,xtol=1e-14)
   dlim.append(sign*angle*(1-1e-9))
  limits[ix]=dlim
 angle={z['row'].encode() for z in rows(R/'QCRM_GOLD_PAIR_01/G2_scaled/scaled_angle_rows.csv')}
 assert len(angle)==17472
 strength={z['mps_row'].encode():False for z in rows(R/'QCRM_GOLD_PAIR_01/BASE/removed_g2_rows.csv')}
 assert len(strength)==6216
 link={};bound={};nodes=[];n=N
 for h in range(1,169):
  first=mp[starts[h]]
  for j in range(52):
   lo,hi=limits[j]
   guess=float(np.clip(x[first+215+j],lo,hi))
   angles=[lo,.45*lo,.45*hi,hi]
   if abs(guess)>1e-4 and min(abs(guess-k) for k in angles)>1e-4:angles.append(guess)
   coords=[first+off+j for off in (111,163,215,319,371)]
   assert all(i not in link for i in coords)
   key=len(nodes)
   for t,col in enumerate(coords):link[col]=(key,t)
   for col in coords[:4]:bound[col]=b' FR'
   bound[first+267+j]=b' FX'
   nodes.append((n,angles));n+=len(angles)
 def row(k,t):return f'H{k}_{t}'.encode()
 def entry(c,r,v):return b'    '+c+b'  '+r+b'  '+repr(v).encode()+b'\n'
 skipbound=set()
 with (F/'native.mps').open('rb') as f,(out/'native.mps').open('xb') as g:
  for raw in f:
   k=raw.split()
   if not raw.startswith(b' '):
    sec=k[0]
    if sec==b'COLUMNS':
     for key in range(len(nodes)):
      for i in range(6):g.write((b' L  ' if i==5 else b' E  ')+row(key,i)+b'\n')
    if sec==b'RHS':
     for key,(st,ds) in enumerate(nodes):
      for offset,d in enumerate(ds):
       c=f'V{st+offset}'.encode()
       for t,v in [(0,2*math.sin(d/2)**2),(1,-math.sin(d)),(2,-d),(5,1.)]:g.write(entry(c,row(key,t),v))
    if sec==b'BOUNDS':
     for key in range(len(nodes)):
      for t in [0,5]:g.write(entry(b'RHS1',row(key,t),1.))
     for rr,seen in strength.items():
      if not seen:g.write(entry(b'RHS1',rr,1e-4))
    if sec==b'ENDATA':
     for col,typ in bound.items():g.write(typ+b' BND1  '+f'V{col}'.encode()+(b'  1' if typ==b' FX' else b'')+b'\n')
   elif sec in (b'ROWS',b'COLUMNS',b'RHS') and k[1] in angle:continue
   elif sec==b'COLUMNS':
    col=int(k[0][1:])
    if col in link and col not in skipbound:
     key,t=link[col];g.write(entry(k[0],row(key,t),1.))
     if t in (0,1):g.write(entry(k[0],row(key,3+t),-1.))
     skipbound.add(col)
   elif sec==b'RHS' and k[1] in strength:
    assert not strength[k[1]];strength[k[1]]=True
    raw=entry(k[0],k[1],float(k[2])+1e-4)
   elif sec==b'BOUNDS' and int(k[2][1:]) in bound:continue
   g.write(raw)
 assert len(skipbound)==5*8736
 shutil.copyfile(S/'native_columns.csv',out/'native_columns.csv')
 prof.update(search_method='Linewise inner hull of exact AC pi terminals and trigonometric QCRM coordinates at nominal magnitude, common original nodal angles',original_mps_sha256=J(S/'export.json')['native_mps_sha256'],angle_states=n-N,positive_G2_margin=1e-4,flat_parent_cost_EUR=145131277123.69244,guide_sha256=sha(rawguide),thermal_ratio=1-1e-7)
 (out/'profile.json').write_text(json.dumps(prof,indent=2));meta.update(variables=n,native_mps_sha256=sha(out/'native.mps'),profile_sha256=sha(out/'profile.json'))
 (out/'export.json').write_text(json.dumps(meta,indent=2));(out/'angle_limits.json').write_text(json.dumps(limits))
 print('READY',n,meta['native_mps_sha256'],flush=True)
if __name__=='__main__':run()
