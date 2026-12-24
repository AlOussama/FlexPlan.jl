from pathlib import Path
from collections import defaultdict
from bisect import bisect_right
import csv,hashlib
r=Path('E:/ResearchResults/FlexPlan_UC_GSCR/KW08_RE70_G2_PQ_20261125_01')
def rows(p):
 with p.open() as fd:yield from csv.DictReader(fd)
tabs=[]
for form,src,base in [('SOC','CONFIRMED_QBOX/SOC-WR_native','BASE_PAIR_20261126/SOC-WR'),('QCRM','CONFIRMED_QBOX/QCRM_native','QCRM_GOLD_PAIR_01/BASE')]:
 src=r/src; b=r/base
 mins={}
 for z in rows(src/'terminal_coordinates.csv'):
  if z['type']=='branch':
   h=int(z['hour']);mins[h]=min(mins.get(h,10**9),int(z['p_index']))
 st=sorted(v-(142 if form=='SOC' else 476) for v in mins.values())
 ids={z['mps_row'].encode():(int(z['hour']),int(z['id'])) for z in rows(b/'removed_g2_rows.csv')}
 data=defaultdict(dict);sen={};rhs=defaultdict(float)
 with (src/'native.mps').open('rb') as fd:
  for l in fd:
   t=l.split()
   if not l[:1].isspace():
    sec=t[0]
    if sec==b'BOUNDS':break
    continue
   if sec==b'ROWS' and t[1] in ids:sen[ids[t[1]]]=t[0]
   elif sec==b'COLUMNS':
    for tag,z in zip(t[1::2],t[2::2]):
     if tag in ids:
      i=int(t[0][1:])
      if form=='SOC':
       u=bisect_right(st,i)-1;i+=u*334+(74 if i<st[u]+141 else 334)
      data[ids[tag]][i]=float(z)
   elif sec==b'RHS':
    for tag,z in zip(t[1::2],t[2::2]):
     if tag in ids:rhs[ids[tag]]=float(z)
 tabs.append((sen,dict(rhs),dict(data)))
assert tabs[0]==tabs[1]
print('MATCH exact removed original G2 expressions, keyed by hour/region',len(tabs[0][0]),sum(map(len,tabs[0][2].values())))
