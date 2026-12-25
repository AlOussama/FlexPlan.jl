import csv,json,numpy as np
from pathlib import Path
from collections import defaultdict
R=Path(__file__).resolve().parent.parent
S=R/'CONFIRMED_QBOX/QCRM_native'
F=R/'QCRM_G0_WITNESS_20261127_01/flat_network_cost'
B=R/'QCRM_GOLD_PAIR_01/BASE_solve'
def rows(p):
 with p.open() as f: yield from csv.DictReader(f)
mp={int(i['index']):int(i['native']) for i in rows(S/'native_columns.csv')}
term=list(rows(S/'terminal_coordinates.csv'))
if __name__=='__main__':
 c=json.loads((R/'CONFIRMED_QBOX/AC_CASE/case.json').read_bytes())['nw']['1']
 print('br',c['branch']['5'])
 g=np.load(B/'native_primal.npy'); flat=np.load(F/'native_primal.npy')
 for h in [1,2,3,168]:
  first=min(int(z['p_index']) for z in term if z['type']=='branch' and int(z['hour'])==h)-475
  idx=np.array([mp[i] for i in range(first,first+683)])
  print('hour',h,'first',first,'native strides',np.unique(np.diff(idx),return_counts=True))
 print('first guide/flat',[(i,g[mp[i]],flat[mp[i]]) for i in [1,38,75,112,164,216,268,320,372,424,476,528,580,632]])
 co=defaultdict(dict)
 with (S/'native.mps').open('rb') as f:
  for raw in f:
   words=raw.split()
   if not raw.startswith(b' '): sec=words[0]
   elif sec==b'COLUMNS':
    v=int(words[0][1:])
    if v>4000:break
    if words[1].startswith(b'R'):co[words[1]][v]=float(words[2])
 for v in [0,111,215,475,527,579]:
  print(v, [(k.decode(),{i:round(a,5) for i,a in vs.items()}) for k,vs in co.items() if v in vs][:16])
