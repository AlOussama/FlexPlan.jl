from pathlib import Path
import json,csv,math,sys,collections,hashlib
import numpy as np
R=Path('E:/ResearchResults/FlexPlan_UC_GSCR/KW08_RE70_G2_PQ_20261125_01');O=Path(sys.argv[1])
casepath=R/'CONFIRMED_QBOX/AC_CASE/case.json';raw=casepath.read_bytes();d=json.loads(raw);net=d['paper_a_network'];names=net['retained_physical_buses'];ix={b:i for i,b in enumerate(names)}
assert not net['eliminated_physical_buses'];Y=np.zeros((37,37),complex)
for b in net['branch_primitives']:
    if not b['status']:continue
    zbase=b['v_base_kv']**2/100;y=zbase/complex(b['r_phys'],b['x_phys']);c=1j*b['b_siemens']*zbase/2;i,j=ix[b['bus0']],ix[b['bus1']]
    Y[i,i]+=y+c;Y[j,j]+=y+c;Y[i,j]-=y;Y[j,i]-=y
B=-Y.imag;pf=0.;qbox=0.;gfm=0.;dc=set();gmin=set();normalization=0.;modes=collections.Counter()
for h,s in d['nw'].items():
    dc.add(len(s['dcline']));gmin.add(s['g_min'])
    for l in s['load'].values():pf=max(pf,abs(l['qd']-l['pd']*math.tan(math.acos(.98))))
    for tab in ['gen','storage','ne_storage']:
        for a in s[tab].values():
            if 'source_class' not in a:continue
            qbox=max(qbox,abs(a['q_block_max']-.4*a['p_block_max']),abs(a['q_block_min']+.4*a['p_block_max']))
            mode=a.get('paper_a_full37_online',{}).get('mode');modes[str(mode)]+=1
            if a['source_class'] in ('SYN','GFM'):
                b=(-1/complex(a['r_src'],a['x_src'])).imag*a['native_source_MVA']/100 if a.get('source_equivalent_type')=='voltage_behind_series_impedance_frozen_E' else a['native_source_MVA']/(100*a['x_src'])
                if 'native_source_kv_referred' in a:
                    bid=a['gen_bus' if tab=='gen' else 'storage_bus'];b*=(s['bus'][str(bid)]['base_kv']/a['native_source_kv_referred'])**2
                normalization=max(normalization,abs(b-a['b_block']))
report=dict(case_sha256=hashlib.sha256(raw).hexdigest(),hours=len(d['nw']),hvdc_counts=sorted(dc),alpha=sorted(gmin),max_load_pf_equation_error_pu=pf,max_online_qbox_coefficient_error_pu=qbox,max_independent_native_source_normalization_error=normalization,source_selector_modes=dict(modes),passive_B0=B.tolist(),passive_edges=int(np.count_nonzero(np.triu(B,1))),matrix_constants={},new_RE_q_coordinates={},full_B_S_M_physical_reconstruction_status='UNVERIFIED',limitation='Original terminal coordinate tables do not identify every selective/PHS strength-count coordinate. The review verifies passive stamping, source-base normalization and complete M ledgers, but does not label an M-r ledger reconstruction as a fully independent physical B/S/M reconstruction.')
for tag in ['LPAC','SOC-WR','QCRM']:
    root=R/'DIRECT_GSCR_PM0217_01'/(tag+'_G3');delta=0.;ct=0;newq=0;zeroavail_ignored=True
    with (root/'audit_terms.csv').open(encoding='utf-8-sig') as f:
        for r in csv.DictReader(f):
            if r['metric']=='M' and r['index']=='0':
                i,j=map(int,r['id'].split('_'));delta=max(delta,abs(float(r['coefficient'])-B[i-1,j-1]));ct+=1
    with (root/'terminal_coordinates.csv').open(encoding='utf-8-sig') as f:
        for r in csv.DictReader(f):
            if r['type']=='added':
                assert float(r['q_factor_pu'])==.4/100 and int(r['online_index'])>0;newq+=1
    report['matrix_constants'][tag]=dict(entries=ct,max_difference_from_independent_passive_stamp=delta,scope='all constant M entries across 168 hours; variable-dependent B/S terms require complete selector semantics')
    report['new_RE_q_coordinates'][tag]=dict(count=newq,factor_pu_per_invested_MW=.004,basis='invested capacity, independent of availability',status='PASS' if newq==12432 else 'FAIL')
(O/'PHYSICAL_CASE_AUDIT.json').write_text(json.dumps(report,indent=2),encoding='utf-8');print(json.dumps({k:v for k,v in report.items() if k!='passive_B0'},indent=2))
