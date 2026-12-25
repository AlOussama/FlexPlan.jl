from pathlib import Path
import csv, json, hashlib, math, collections, shutil
import h5py
res=Path('E:/ResearchResults/FlexPlan_UC_GSCR')
out=res/'KW08_RE70_G2_PQ_20261125_01'/'source_audit'
original=res/'TECH_FULL37_KW08_RE70_STRENGTH_COMPARISON_20261118_01'/'CASES'/'G2'
src=Path('D:/Projekte/Code/pypsatomatpowerx/data')
def sha(p):
    h=hashlib.sha256()
    with p.open('rb') as f:
        for buf in iter(lambda:f.read(1048576),b''): h.update(buf)
    return h.hexdigest()
def put(p,obj):
    with p.open('x',encoding='utf-8') as f: json.dump(obj,f,ensure_ascii=False,indent=2,allow_nan=False)
assert out.drive=='E:' and shutil.disk_usage(out.parent).free>1024**3
out.mkdir(exist_ok=False)
manifest=json.loads((original/'receipt.json').read_bytes())
assert sha(original/'case.json')==manifest['case_sha256']=='c154322ea868313405ac7be70c541ad87839bbb070ac2fa556f18c1d2547e2d5'
d=json.loads((original/'case.json').read_bytes()); sp=d['paper_a_extension']['full37_specification']
nc=src/'elec_s_37.nc'; inventory=res/'M1_LOCAL37_20261110_01/LOCAL37_ORIGINAL_CANDIDATE_INVENTORY_AND_PROVENANCE_DELTA.json'
inv=json.loads(inventory.read_bytes())
assert sha(nc)==inv['netcdf']['sha256']==sp['original_netcdf_sha256']
sources={}
for row in inv['files']:
    f=src/'elec_s_37_csv'/row['file']
    sources[row['file']]=sha(f)
    assert sources[row['file']]==row['sha256']
def records(filename):
    with (src/'elec_s_37_csv'/filename).open(encoding='utf-8-sig',newline='') as f: return list(csv.DictReader(f))
lines={r['name']:r for r in records('lines.csv')}
with h5py.File(nc,'r') as f:
    fields=sorted(f.keys())
    ids=[x.decode() if isinstance(x,bytes) else str(x) for x in f['lines_i'][:]]
    native_ratings=dict(zip(ids,f['lines_s_nom'][:]))
    assert set(native_ratings)==set(lines)
    for i,r in lines.items(): assert math.isclose(float(r['s_nom']),float(native_ratings[i]),rel_tol=1e-12)
originals={t:{r['name']:r for r in records(fn)} for t,fn in [('gen','generators.csv'),('storage','storage_units.csv'),('dcline','links.csv'),('load','loads.csv')]}
added=set(); effect=collections.Counter(); carrier_count=collections.Counter()
max_line_diff=0.; qd_zero=0; assets=[]
for hour in range(1,169):
    n=d['nw'][str(hour)]
    assert n['per_unit'] and n['baseMVA']==100
    bess=set()
    for s in n['branch'].values():
        r=lines[s['name']]
        diff=abs(100*s['rate_a']-float(r['s_nom'])*float(r['s_max_pu']))
        max_line_diff=max(max_line_diff,diff)
        assert diff<1e-8
    qd_zero+=sum(v['qd']==0. for v in n['load'].values())
    for table in ('gen','storage','dcline','load'):
        for id,v in n[table].items():
            name=v['name']; carrier=v.get('carrier','load'); is_bess=table=='storage' and carrier in ('battery','BESS-GFM')
            if is_bess:
                assert name.startswith('candidate_bess_') and v['p_block_max_MW']==v['S_block_MVA']==25 and v['n0']==0
                assert not any(k in v for k in ('terminal_rating_block_MVA','terminal_pq_halfspaces'))
                v['terminal_rating_block_MVA']=25.
                v['terminal_pq_halfspaces']=[[0.,1.,0.4],[0.,-1.,0.4]]
                bess.add((id,name,carrier))
                effect['bess_snapshot_records_updated']+=1
            if hour==1:
                state='owner_new_BESS_25MVA_class_envelope_only' if is_bess else 'no_qualified_terminal_PQ' if table!='load' else 'active_demand_only'
                assets.append((table,id,name,carrier,name in originals[table],state))
                carrier_count[carrier]+=1
    if hour==1: added=bess
    assert bess==added and len(bess)==74
p=out/'G2_partial_PQ_case.json'
with p.open('x',encoding='utf-8') as f: json.dump(d,f,separators=(',',':'),allow_nan=False,ensure_ascii=False)
del d
with (out/'asset_coverage.csv').open('x',newline='',encoding='utf-8') as f:
    w=csv.writer(f);w.writerow(['table','id','case_name','carrier','exact_name_in_original_table','status']);w.writerows(assets)
result=dict(parent=manifest,derived_case_sha256=sha(p),original_netcdf_sha256=sha(nc),csv_sha256=sources,netcdf_fields=fields,case_hours=168,
  source_registry_blob='f4f69c0bce7e8ee049623258a8f334c3c0102a31',governance_scope_blob='c8aa6dd6490a4e519c4364df4d2e1dddb265e6ea',
  bess_candidates=len(added),carrier_counts=carrier_count,updates=effect,verified_branch_ratings=52,verified_branch_hours=52*168,max_rate_a_difference_MVA=max_line_diff,
  default_zero_qd_bus_hours=qd_zero,asset_coverage_sha256=sha(out/'asset_coverage.csv'),partial_status='Original-derived, BESS design rating and study outer bounds only. Standby and operating policy unspecified. Full37 AC study requires additional inputs or approved scenario assumptions.',
  time_series_identity='The 168 snapshots and all original fields are preserved. Only two additive keys on the 74 candidate storage rows per snapshot.')
assert len(sources)==15 and qd_zero==6216
put(out/'audit.json',result)
print('G2 partial case',result['derived_case_sha256'],'BESS rows',dict(effect),'CSV',len(sources))

