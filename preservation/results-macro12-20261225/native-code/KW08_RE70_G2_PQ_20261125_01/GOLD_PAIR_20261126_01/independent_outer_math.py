"""Independent replay of actual QCP-to-LP inequalities. No optimizer imported."""
import collections,csv,hashlib,json,math,sys
from fractions import Fraction as F
from pathlib import Path
from functools import lru_cache
root=Path(__file__).resolve().parent
study=root.parent
def sha(p):
    with p.open('rb') as stream:return hashlib.file_digest(stream,'sha256').hexdigest()
def load(p):return json.loads(p.read_bytes())
def dump(path,result):
    path.write_text(json.dumps(result,indent=2)+'\n',encoding='utf8')
@lru_cache(maxsize=500000)
def num(x,mode):
    return F(float(x)) if mode=='binary64' else F(x.decode())
def parse(f):
    content=hashlib.sha256();common=hashlib.sha256()
    q={};a=collections.defaultdict(dict);sense={};rhs={};lb={};order=[]
    objterms=hashlib.sha256();excluded=collections.Counter()
    with f.open('rb') as stream:
        for line in stream:
            content.update(line)
            if not line[:1].isspace():
                t=line.split();section=t[0];order.append(section)
                if section==b'QCMATRIX':
                    name=t[1];assert name not in q;q[name]={}
                if section not in (b'QCMATRIX',b'ENDATA'):common.update(line)
                continue
            t=line.split()
            if section==b'QCMATRIX':
                x,y,v=t;assert (x,y) not in q[name];q[name][x,y]=v
            elif section==b'COLUMNS' and t[1].startswith(b'qc'):
                col,row,val=t;assert col not in a[row];a[row][col]=val;excluded['QC_affine_terms']+=1
            elif section==b'RHS' and t[1].startswith(b'qc'):
                label,row,val=t;assert row not in rhs;rhs[row]=val
            else:
                common.update(line)
                if section==b'ROWS' and t[1].startswith(b'qc'):sense[t[1]]=t[0]
                if section==b'BOUNDS':
                    kind,label,col,*v=t
                    if kind in [b'FR',b'MI']:lb[col]=None
                    elif kind in [b'LO',b'FX']:lb[col]=v[0]
                    else:assert kind in [b'UP',b'PL']
                if section in (b'COLUMNS',b'RHS') and t[1]==b'OBJ':objterms.update(line)
    assert order[-1]==b'ENDATA'
    return dict(file_sha=content.hexdigest(),common=common.hexdigest(),obj=objterms.hexdigest(),q=q,a=a,sense=sense,rhs=rhs,lb=lb,sections=collections.Counter(order))
def provenance(tag):
    meta=load(root/tag/'profile.json')
    src_base=study/'BASE_PAIR_20261126'
    src_g2=study/'CONFIRMED_QBOX'
    candidates=[src_base/'LPAC',src_base/'SOC-WR',src_g2/'LPAC_native',src_g2/'SOC-WR_native',src_base/'SOC-WR_angle_scaled',root/'SOC_G2_model']
    matches=[p for p in candidates if load(p/'export.json')['native_mps_sha256']==meta['parent_mps_sha256']]
    assert len(matches)==1
    src=matches[0]; original=(src_base/('LPAC' if tag.startswith('LPAC') else 'SOC-WR')) if '_BASE_' in tag else (src_g2/('LPAC_native' if tag.startswith('LPAC') else 'SOC-WR_native'))
    return src,original
def verify_scaling(source,original):
    if source==original:return {'kind':'original native MPS directly','original_sha256':sha(original/'native.mps')}
    # Verify each raw line in lockstep after accounting for one dyadic row multiplier.
    prof=load(source/'profile.json');g=F(float(prof['angle_row_multiplier']))
    changed=collections.Counter();affected=set();a=source/'native.mps';b=original/'native.mps'
    from itertools import zip_longest
    with a.open('rb') as A,b.open('rb') as B:
        for l1,l2 in zip_longest(A,B):
            assert l1 and l2
            if not l1[:1].isspace(): assert l1==l2;section=l1.split()[0]
            if l1==l2:continue
            t1,t2=l1.split(),l2.split()
            assert section==b'COLUMNS' and len(t1)==len(t2)==3 and t1[:2]==t2[:2]
            assert F(float(t1[2]))==g*F(float(t2[2]))
            affected.add(t1[1]);changed[t1[1]]+=1
    assert len(affected)==17472 and set(changed.values())=={2}
    # Positive rescaling also requires that each affected *entire* original row
    # had exactly those two entries, a zero RHS and no quadratic terms.
    full=collections.Counter();sense={};nonzero_rhs=set();quad=set()
    with b.open('rb') as stream:
        for line in stream:
            if not line[:1].isspace():
                t=line.split();section=t[0]
                if section==b'QCMATRIX':quad.add(t[1])
                continue
            if section in (b'COLUMNS',b'RHS',b'ROWS'):
                t=line.split()
                if section==b'ROWS' and t[1] in affected:sense[t[1]]=t[0]
                elif section in (b'COLUMNS',b'RHS'):
                    for row,token in zip(t[1::2],t[2::2]):
                        if row in affected and float(token)!=0:
                            if section==b'COLUMNS':full[row]+=1
                            else:nonzero_rhs.add(row)
    assert set(full)==affected==set(sense) and set(full.values())=={2}
    assert set(sense.values())<={b'L',b'G'} and not nonzero_rhs and not quad.intersection(affected)
    return {'kind':'identical rows plus exact positive power-of-two multiplication in native binary64 coordinates','scale':str(g),'rows':len(affected),'original_sha256':sha(b)}
def inspect(tag):
    out=root/tag;source,original=provenance(tag)
    p=parse(source/'native.mps');t=parse(out/'native.mps')
    assert p['file_sha']==load(out/'profile.json')['parent_mps_sha256'] and t['file_sha']==load(out/'export.json')['native_mps_sha256']
    assert p['common']==t['common'] and p['obj']==t['obj'] and sha(source/'native_columns.csv')==sha(out/'native_columns.csv')
    assert not t['q'] and p['sense']==t['sense'] and len(p['q'])==len(t['sense'])==26208 and set(p['q'])==set(t['sense'])
    scale=verify_scaling(source,original)
    domains=collections.Counter();bounds={};evidence={}
    for mode in ('binary64','decimal_tokens'):
        counts=collections.Counter();failures=collections.Counter();ex={}
        def record(family,row,check,value):
            counts[family]+=1
            if not check:
                failures[family]+=1
                ex.setdefault(family,dict(row=row.decode(),detail=str(value)))
        for row,qraw in p['q'].items():
            q={xy:num(v,mode) for xy,v in qraw.items()}
            aa={k:num(v,mode) for k,v in p['a'][row].items()}
            bb={k:num(v,mode) for k,v in t['a'][row].items()}
            # Original affines must remain exactly as signed in the source, with
            # support disjoint from the quadratic coordinates in the cosine family.
            for k in aa: assert k in bb and aa[k]==bb[k]
            diff={k:v for k,v in bb.items() if k not in aa}
            diag={i:v for (i,j),v in q.items() if i==j}
            rr=num(p['rhs'].get(row,b'0'),mode);rp=num(t['rhs'].get(row,b'0'),mode)
            if p['sense'][row]==b'G':
                head,=[i for i,k in diag.items() if k==1];tails={i for i,k in diag.items() if k==-1}
                assert len(diag)==len(q)==1+len(tails) and rr==rp==0 and not aa and diff[head]==1 and set(diff)<={head}|tails
                bound=p['lb'].get(head,b'0')
                assert bound is not None and num(bound,mode)>=0
                squared=sum(diff.get(k,0)**2 for k in tails)
                record('positive_head_SOC',row,squared<=1,squared)
                if mode=='binary64':domains['head_nonnegative_by_MPS_default_or_bound']+=1
            elif len(q)==2:
                assert p['sense'][row]==b'L' and not aa and len(diag)==2 and set(diag.values())=={1} and rr>=0 and set(diff)<=set(diag)
                nn=sum(k*k for k in diff.values())
                record('thermal_disc',row,rp>=0 and rp*rp>=rr*nn,rp*rp-rr*nn)
            else:
                assert p['sense'][row]==b'L' and len(diag)==2 and len(q)==4 and len(aa)==1 and list(aa.values())==[1]
                u,v=diag;k=diag[u]
                assert k>0 and diag[v]==k and q[u,v]==q[v,u]==-k and set(diff)<={u,v} and rr==1
                h=diff.get(u,0);assert diff.get(v,0)==-h
                slack=rp-rr-h*h/(4*k)
                record('cosine_with_original_affine_cs',row,slack>=0,slack)
        evidence[mode]=dict(counts=dict(counts),failed=dict(failures),first_counterexamples=ex)
    res={'reviewer':'/root/math_r','script_sha256':sha(Path(__file__)),'generator_sha256':sha(Path('D:/Projekte/Code/FlexPlan_UC_GSCR/scripts/paper_a/gold_outer_cost.py')),'source':str(source),'target':str(out),'original_sha256':scale['original_sha256'],'source_sha256':p['file_sha'],'outer_sha256':t['file_sha'],'common_non_QC_row_column_rhs_domain_bytes_sha256':p['common'],'unchanged_objective_records_sha256':p['obj'],'column_mapping_sha256':sha(out/'native_columns.csv'),'original_coordinate_mapping':scale,'checks':evidence,'domain_coverage':dict(domains),'proof':'SOC: h>=0 and h*h>=sum(t_i*t_i) imply h>=d.t whenever ||d||<=1. Thermal disc: maximum of d.t is sqrt(RHS)*||d||. Cosine: cs+k(a-b)^2<=r implies cs+s(a-b)<=r+s^2/(4k); retain source cs coefficient. No anchor feasibility is required for these inequalities.','original_native_binary64_outer':not bool(evidence['binary64']['failed']),'decimal_text_outer_on_reported_parent':not bool(evidence['decimal_tokens']['failed'])}
    assert res['original_native_binary64_outer'],res
    dest=out/'independent_outer_formulation_math.json';dump(dest,res)
    print(tag,sha(dest),res['checks'],flush=True)
if __name__=='__main__':
    inspect(sys.argv[1])

