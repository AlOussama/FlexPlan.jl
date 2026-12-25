"""Ordinary QCP rows and finite domains under exact deletion of only G3 allocation/bridge variables."""
from g0_week import *
from g3_physical_extension import selected
from collections import Counter
import struct
def hm(buf):return int.from_bytes(hashlib.sha256(buf).digest(),'little')
@lru_cache(16384)
def atom(tag, j,k,x):return hm(struct.pack('<ciid',tag,j,k,x))
MOD=1<<256
def fingerprint(src,drop,ignored):
 n=J(src/'export.json')['variables'];m=np.cumsum(np.array([k not in drop for k in range(n)],np.int64))-1
 rm={};state=[];cnt=[];special=None;bounds=hashlib.sha256();nb=0
 lastcol=None
 with (src/'native.mps').open('rb') as f:
  for l in f:
   t=l.split()
   if not l[:1].isspace():
    sec=t[0]
    if sec==b'QCMATRIX':qi=rm.get(t[1],None)
    continue
   if sec==b'ROWS':
    s,r=t
    if r in ignored:continue
    rm[r]=len(state);state.append(hm(s));cnt.append(0)
    if s==b'N':assert special is None;special=rm[r]
   elif sec==b'COLUMNS':
    k0=int(t[0][1:]);k=int(m[k0])
    for r,v in zip(t[1::2],t[2::2]):
     j=rm.get(r,None)
     if j is None:continue
     assert k0 not in drop;v=float(v)
     if v:state[j]=(state[j]+atom(b'a',k,0,v))%MOD;cnt[j]+=1
   elif sec==b'QCMATRIX' and qi is not None:
    k0=int(t[0][1:]);assert k0 not in drop;k=int(m[k0])
    for c,v in zip(t[1::2],t[2::2]):
     c0=int(c[1:]);assert c0 not in drop;a=float(v)
     if a:state[qi]=(state[qi]+atom(b'q',k,int(m[c0]),a))%MOD;cnt[qi]+=1
   elif sec==b'RHS':
    for r,v in zip(t[1::2],t[2::2]):
     j=rm.get(r,None);a=float(v)
     if j is not None and a:state[j]=(state[j]+atom(b'r',0,0,a))%MOD;cnt[j]+=1
   elif sec==b'BOUNDS':
    k0=int(t[2][1:]);a=float(t[3]) if len(t)==4 else 0.
    if k0 not in drop:bounds.update(t[0]+struct.pack('<id',int(m[k0]),a));nb+=1
 assert special is not None
 objective=hex(state[special]);data=sorted(struct.pack('<I',n)+s.to_bytes(32,'little') for n,s in zip(cnt,state))
 sh=hashlib.sha256()
 for item in data:sh.update(item)
 return dict(total_retained_native_columns=int(m[-1]+1),rows_with_objective=len(data),total_nonzero_affine_quadratic_rhs=sum(cnt),all_sorted_row_fingerprints_sha256=sh.hexdigest(),objective=objective,finite_domain_record_count=nb,domain_sha256=bounds.hexdigest())
def go(tag):
 w=Week(tag);src=R/'DIRECT_GSCR_PM0217_01'/({'SOC':'SOC-WR','LPAC':'LPAC','QCRM':'QCRM'}[tag]+'_G3');na=J(src/'export.json')['variables']
 aux={b'V'+str(i).encode() for i in range(na-26208,na)}
 brr,_,_,_=selected(src,colset=aux);brr=set(brr);assert len(brr)==26208
 aff,_,_,_=selected(src,rowset=brr)
 q=set().union(*(set(c) for c in aff.values()))-aux;assert len(q)==17472
 qr,_,_,_=selected(src,colset=q);nr=set(qr)-brr;assert len(nr)==6216
 qc=set();withaux=False
 with (src/'native.mps').open('rb') as f:
  for l in f:
   if not l[:1].isspace():
    t=l.split();sec=t[0]
    if sec==b'QCMATRIX':current=t[1]
   elif sec==b'QCMATRIX' and l.split()[0] in aux:qc.add(current)
 assert len(qc)==8736
 removed={int(j[1:]) for j in aux|q};assert na-len(removed)==w.meta['variables']
 a=fingerprint(w.base,set(),set());b=fingerprint(src,removed,brr|nr|qc);ok=a==b
 rec=dict(status='EXACT_ORIGINAL_NETWORK_G0_TO_G3' if ok else 'FINGERPRINT_MISMATCH',base=a,G3_ordinary=b,removed={'allocation_and_bridge_columns':len(removed),'node_affine_rows':len(nr),'bridge_equations':len(brr),'edge_cones':len(qc)},algorithm='Native retained coordinates are exact in order after excluding G3 allocation/conic-bridge variables. For each row, include original sense, signed exact-IEEE coefficient and ordered column index for affine and quadratic monomials, and RHS. Compare SHA-256 fingerprints over a sorted multiset of all rows, all ordinary domain records in order, and the objective. Every column and constraint with strength support is separately covered by the physical-G0-to-native-G3 extension audit.',original_network_sha256=H(w.base/'native.mps'),G3_sha256=H(src/'native.mps'),case_sha256=w.meta['case_sha256'],checker_sha256=H(__file__))
 d=D/tag;d.mkdir(exist_ok=True);W(d/'physical_G0_to_native_G3_network.json',rec);print(tag,rec['status'],a,b if not ok else '',flush=True)
if __name__=='__main__':go(sys.argv[1])

