"""Recover selector axes from prescribed ORIGINAL algebra, then rebuild B/S/M.

No M-r identity is used to reconstruct physical strength or exposure.
"""
from pathlib import Path
import json,csv,math,hashlib,collections,sys,traceback
import numpy as np
R=Path('E:/ResearchResults/FlexPlan_UC_GSCR/KW08_RE70_G2_PQ_20261125_01');O=Path(sys.argv[1])
def J(p):return json.loads(p.read_bytes())
def H(p):
    with p.open('rb') as f:return hashlib.file_digest(f,'sha256').hexdigest()
def rows(p):
    with p.open(encoding='utf-8-sig',newline='') as f:yield from csv.DictReader(f)
d=J(R/'CONFIRMED_QBOX/AC_CASE/case.json');net=d['paper_a_network'];names=net['retained_physical_buses'];regions={s:i for i,s in enumerate(names)}
B0=np.array(J(O/'PHYSICAL_CASE_AUDIT.json')['passive_B0']);base=100
raw=Path('D:/Projekte/Code/pypsatomatpowerx/data/elec_s_37_csv')
assets={r['name']:r for r in rows(raw/'generators.csv')}
stamps={r['snapshot'].replace('T',' '):r[''] for r in rows(raw/'snapshots.csv')}
dates=J(R.parent/'TECH_FULL37_FIVE_WEEKS_RE50_20261115_01/AP1_EXPORT/week_8/case_manifest.json')['selected_snapshots']
order={stamps[s]:i+1 for i,s in enumerate(dates)}
availability={order[r['']]:r for r in rows(raw/'generators-p_max_pu.csv') if r[''] in order}
allreports={}
for tag,folder,axisdir in [('LPAC',R/'G0_EIGEN_CUTS_20261127_01/LPAC/gfm_reclassification',O/'reused_strength/LPAC'),('SOC-WR',R/'G0_EIGEN_CUTS_20261127_01/SOC/direct_sdp_pilot_local_polish',O/'reused_strength/SOC'),('QCRM',R/'QCRM_G0_WITNESS_20261127_01/nominal_g2_cost',O/'reused_qcrm_strength/QCRM')]:
    try:
        src=R/'DIRECT_GSCR_PM0217_01'/(tag+'_G3');pin={name:H(src/name) for name in ['native.mps','audit_terms.csv','terminal_coordinates.csv','native_columns.csv']}
        axis={int(r['index']):int(r['native']) for r in rows(src/'native_columns.csv')};invaxis={v:k for k,v in axis.items()}
        actual=collections.defaultdict(dict);constant={}
        for r in rows(src/'audit_terms.csv'):
            if r['metric']!='M':continue
            h=int(r['hour']);i,j=map(int,r['id'].split('_'));k=int(r['index']);v=float(r['coefficient'])
            if k:
                assert i==j and k not in actual[h,i-1];actual[h,i-1][k]=v
            else:constant[h,i-1,j-1]=v
        coords=list(rows(src/'terminal_coordinates.csv'));select={};known=set()
        for r in coords:
            h=int(r['hour']);typ=r['type']
            if typ not in ['gen','storage','ne_storage']:continue
            obj=d['nw'][str(h)][typ][r['id']];na=int(r['online_index']);known.add(na)
            mode=obj.get('paper_a_full37_online',{}).get('mode')
            if mode in ['SELECTIVE_SYN','PHS_SYN']:select[axis[na]]=(h,typ,r['id'],mode,na)
        candidates={axis[k] for dd in actual.values() for k,v in dd.items() if v>0 and k not in known}
        selectedcols=set(select)|candidates;partial=collections.defaultdict(dict);senses={};section=None
        with (src/'native.mps').open('rb') as f:
            for l in f:
                t=l.split()
                if not l[:1].isspace():
                    section=t[0]
                    if section==b'QCMATRIX':break
                elif section==b'ROWS':senses[t[1]]=t[0]
                elif section==b'COLUMNS':
                    col=int(t[0][1:])
                    if col in selectedcols:
                        for r,v in zip(t[1::2],t[2::2]):
                            if float(v):partial[r][col]=float(v)
        proposals={}
        for row,terms in partial.items():
            if senses[row]!=b'L':continue
            nas=[k for k,v in terms.items() if k in select and v==-1]
            cs=[k for k,v in terms.items() if k in candidates and v==1]
            if len(nas)==len(cs)==1:proposals[row]=(nas[0],cs[0])
        del partial,senses
        full=collections.defaultdict(dict);rhs=collections.defaultdict(float)
        with (src/'native.mps').open('rb') as f:
            for l in f:
                t=l.split()
                if not l[:1].isspace():
                    section=t[0]
                    if section==b'QCMATRIX':break
                elif section==b'COLUMNS':
                    col=int(t[0][1:])
                    for r,v in zip(t[1::2],t[2::2]):
                        if r in proposals and float(v):full[r][col]=float(v)
                elif section==b'RHS':
                    for r,v in zip(t[1::2],t[2::2]):
                        if r in proposals:rhs[r]=float(v)
        recovered={};ledger=[]
        for row,(na,c) in proposals.items():
            h,typ,i,mode,idx=select[na];terms=full[row]
            expectedlen=2 if mode=='SELECTIVE_SYN' else 3
            if len(terms)!=expectedlen or rhs[row]!=0:continue
            other={k:v for k,v in terms.items() if k not in (na,c)}
            if mode=='PHS_SYN' and list(other.values())!=[1.]:continue
            key=(h,typ,i);assert key not in recovered
            recovered[key]=invaxis[c];ledger.append(dict(hour=h,type=typ,id=i,mode=mode,online_JuMP_index=idx,strength_JuMP_index=invaxis[c],native_row=row.decode(),native_coefficients={str(k):v for k,v in terms.items()}))
        assert len(recovered)==len(select),(len(recovered),len(select))
        Bd=collections.defaultdict(dict);Sd=collections.defaultdict(dict)
        for r in coords:
            h=int(r['hour']);typ=r['type'];i=r['id'];sn=d['nw'][str(h)]
            if typ in ['gen','storage','ne_storage']:
                obj=sn[typ][i];reg=regions[obj['region_id']];na=int(r['online_index']);cls=obj['source_class'];mode=obj.get('paper_a_full37_online',{}).get('mode')
                if cls=='GFL':Sd[h,reg][na]=obj['mu_fl']*obj['p_block_max_MW']/base
                elif cls in ['SYN','GFM'] and not obj['fixed_strength_already_in_network'] and mode!='GFM_ZERO_STRENGTH':
                    b=(-1/complex(obj['r_src'],obj['x_src'])).imag*obj['native_source_MVA']/base if obj.get('source_equivalent_type')=='voltage_behind_series_impedance_frozen_E' else obj['native_source_MVA']/(base*obj['x_src'])
                    if 'native_source_kv_referred' in obj:
                        bid=obj['gen_bus' if typ=='gen' else 'storage_bus'];b*=(sn['bus'][str(bid)]['base_kv']/obj['native_source_kv_referred'])**2
                    count=recovered[h,typ,i] if mode in ['SELECTIVE_SYN','PHS_SYN'] else na
                    Bd[h,reg][count]=obj['mu_str']*b
            elif typ=='added':
                reg=regions[assets[i]['bus']];Sd[h,reg][int(r['online_index'])]=float(availability[h][i])/base
        mismatch=[];mx=0.;terms=0
        for h in range(1,169):
            for i in range(37):
                alpha=d['nw'][str(h)]['g_min'];want=collections.defaultdict(float)
                for k,v in Bd[h,i].items():want[k]+=v
                for k,v in Sd[h,i].items():want[k]-=alpha*v
                want={k:v for k,v in want.items() if v};got={k:v for k,v in actual[h,i].items() if v}
                if set(want)!=set(got):mismatch.append([h,i+1,'support',len(want),len(got)])
                for k in set(want)|set(got):mx=max(mx,abs(want.get(k,0)-got.get(k,0)));terms+=1
        assert not mismatch and mx==0,(mismatch[:3],mx)
        drop=set(np.load(axisdir/'native_G3_only_rows_cols.npz')['dropped'].tolist());n=J(src/'export.json')['variables'];projection=np.cumsum(np.array([k not in drop for k in range(n)]))-1
        x=np.load(folder/'native_primal.npy');assert len(x)==n-len(drop)
        value=lambda k:float(x[projection[axis[k]]])
        Bs=np.broadcast_to(B0,(168,37,37)).copy();S=np.zeros((168,37));M=Bs.copy();ledgerM=np.zeros_like(M)
        for h in range(1,169):
            for i in range(37):
                Bs[h-1,i,i]+=math.fsum(v*value(k) for k,v in Bd[h,i].items());S[h-1,i]=math.fsum(v*value(k) for k,v in Sd[h,i].items())
                M[h-1,i,i]=Bs[h-1,i,i]-d['nw'][str(h)]['g_min']*S[h-1,i]
                for j in range(i,37):
                    z=constant[h,i,j]+(math.fsum(v*value(k) for k,v in actual[h,i].items()) if i==j else 0)
                    ledgerM[h-1,i,j]=ledgerM[h-1,j,i]=z
        eig=np.linalg.eigvalsh(M)[:,0];out=O/('PHYSICAL_B_S_M_'+tag+'.npz')
        np.savez_compressed(out,B=Bs,S_diag=S,M=M,original_ledger_M=ledgerM,hourly_G0_min=eig)
        for name,h in pin.items():assert H(src/name)==h
        rec=dict(status='PASS',evidence_class='INDEPENDENT_PHYSICAL_COEFFICIENT_RECONSTRUCTION_WITH_ORIGINAL_SELECTOR_ROW_RECOVERY',input_hashes=pin,selectors_recovered=len(recovered),selective_SYN=sum(r['mode']=='SELECTIVE_SYN' for r in ledger),PHS_SYN=sum(r['mode']=='PHS_SYN' for r in ledger),checked_variable_coefficients=terms,max_variable_coefficient_difference=mx,source_axis_binding='Exact prescribed count<=online or count+pump<=online rows uniquely matched in complete original native MPS',physical_vs_original_M_max_abs=float(np.max(abs(M-ledgerM))),physical_minimum_eigenvalue=float(eig.min()),hourly_minimum_eigenvalues=eig.tolist(),physical_arrays_file=out.name,physical_arrays_sha256=H(out),native_primal_sha256=H(folder/'native_primal.npy'),selector_ledger=ledger,limitation='Passive stamping is independently computed in floating arithmetic (constant difference reported); this does not supply the absent original G0 native PSD transmission.')
        allreports[tag]=rec;print(tag,'PASS',len(recovered),mx,rec['physical_vs_original_M_max_abs'],flush=True)
    except Exception as e:
        allreports[tag]=dict(status='UNVERIFIED',error=repr(e),traceback=traceback.format_exc());traceback.print_exc()
    (O/'PHYSICAL_MATRIX_RECONSTRUCTION.json').write_text(json.dumps(allreports,indent=2,allow_nan=False),encoding='utf-8')
