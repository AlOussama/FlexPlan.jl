"""Exact lower bounds from original variable domains plus original scalar singleton rows."""
import collections,sys
from pathlib import Path
from fractions import Fraction
import numpy as np
from independent_gold import G,reference,sha,write,read
def calculate(p):
    kinds={};n=0;sec=b'';obj={};constant=0.;lo={};hi={}
    with p.open('rb') as f:
        for line in f:
            if not line.startswith(b' '):
                w=line.split();sec=w[0]
                if sec==b'COLUMNS':
                    count=np.zeros(n+1,dtype='uint8'); col=np.zeros(n+1,dtype='int32');coef=np.zeros(n+1);rhs=np.zeros(n+1); col2=np.zeros(n+1,dtype='int32');coef2=np.zeros(n+1)
                continue
            v=line.split()
            if sec==b'ROWS':
                if v[1].startswith(b'R'):
                    j=int(v[1][1:]);kinds[j]=v[0];n=max(n,j)
            elif sec==b'COLUMNS':
                i=int(v[0][1:])
                if v[1]==b'OBJ':
                    if float(v[2]): obj[i]=-float(v[2])
                elif v[1].startswith(b'R'):
                    j=int(v[1][1:]);k=float(v[2])
                    if not k:continue
                    if count[j]==0:col[j]=i;coef[j]=k;count[j]=1
                    elif count[j]==1:col2[j]=i;coef2[j]=k;count[j]=2
                    else:count[j]=3
            elif sec==b'RHS':
                if v[1]==b'OBJ': constant=float(v[2])
                elif v[1].startswith(b'R'):rhs[int(v[1][1:])]=float(v[2])
            elif sec==b'BOUNDS':
                typ,_,var,*value=v
                i=int(var[1:])
                
                z=float(value[0]) if value else None
                if typ in (b'FR',b'MI'):lo[i]=None
                if typ in (b'FR',b'PL'):hi[i]=None
                if typ in (b'FX',b'LO'):lo[i]=Fraction(z)
                if typ in (b'FX',b'UP'):hi[i]=Fraction(z)
            elif sec==b'QCMATRIX':break
    applied={};recovered=0;missing=[]
    for j in np.flatnonzero(count==1):
        i=int(col[j])
        
        new=Fraction(rhs[j])/Fraction(coef[j]);sense=kinds[j];sgn=coef[j]
        if sense==b'E' or (sense==b'G' and sgn>0) or (sense==b'L' and sgn<0):
            if lo.get(i,Fraction()) is None or new>lo.get(i,Fraction()):
                if lo.get(i,Fraction()) is None and obj.get(i,0)>0:recovered+=1
                lo[i]=new;applied[(i,'lo')]=j
        if sense==b'E' or (sense==b'L' and sgn>0) or (sense==b'G' and sgn<0):
            if hi.get(i) is None or new<hi[i]:
                if hi.get(i) is None and obj.get(i,0)<0:recovered+=1
                hi[i]=new;applied[(i,'hi')]=j
    twos=list(np.flatnonzero(count==2));derived=0
    for passno in range(3):
        new_count=0
        for j in twos:
            co1,co2=int(col[j]),int(col2[j]);a1,a2=coef[j],coef2[j];h=rhs[j];kind=kinds[j]
            for i,a,y,b in ((co1,a1,co2,a2),(co2,a2,co1,a1)):
                c=obj.get(i)
                if c is None:continue
                if c>0 and lo.get(i,Fraction()) is not None:continue
                if c<0 and hi.get(i) is not None:continue
                lower_case=(c*a>0)
                if kind!=b'E' and kind!=(b'G' if lower_case else b'L'):continue
                needs_high=(b>0)==lower_case
                bound=hi.get(y) if needs_high else lo.get(y,Fraction())
                if bound is None:continue
                implied=(Fraction(h)-Fraction(b)*bound)/Fraction(a)
                if c>0:lo[i]=implied
                else:hi[i]=implied
                new_count+=1
        derived+=new_count
        if new_count==0:break
    value=Fraction(constant)
    for i,c in obj.items():
        v=lo.get(i,Fraction()) if c>0 else hi.get(i)
        if v is None:missing.append(i)
        else:value+=Fraction(c)*v
    value*=-(2**20)
    return dict(twovar_row_recoveries=derived,finite=not missing,n_unbounded_cost_coordinates=len(missing),unbounded_examples=missing[:10],recovered_previously_unbounded_favorable_coordinates=recovered,adjusted_bound_coordinates=len(applied),EUR_per_year=float(value) if not missing else None,numerator=str(value.numerator) if not missing else None,denominator=str(value.denominator) if not missing else None)
name=sys.argv[1];form,mode,old,model=reference(name);p=model/'native.mps'
assert sha(p)==read(G/name/'independent_model.json')['historical_mps_sha256']
r=calculate(p)
write(G/name/'independent_pairrow_cost_upper.json',dict(original_MPS_sha256=sha(p),method='exact binary64 coefficients in original singleton and two-variable scalar rows and variable domains; original unscaled objective including constant',bound_on_all_feasible_costs=r))
print(r)

