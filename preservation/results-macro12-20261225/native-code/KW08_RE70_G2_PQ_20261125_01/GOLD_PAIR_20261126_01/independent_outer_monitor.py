"""Watch only the four known outer exports. Invoke static/dual reviewers; no solves."""
import json,sys,time,subprocess
from pathlib import Path
root=Path(__file__).resolve().parent
tags=('LPAC_BASE_outer','LPAC_G2_outer','SOC_BASE_outer','SOC_G2_outer')
done=set();seen=set()
while len(done)<len(tags):
    for name in tags:
        folder=root/name
        if name in done or not (folder/'export.json').exists():continue
        if not (folder/'independent_outer_formulation_math.json').exists():
            subprocess.run([sys.executable,'-B',str(root/'independent_outer_math.py'),name],check=True)
        if name not in seen:
            print('formulation verified',name,flush=True);seen.add(name)
        if (folder/'outcome.json').exists():
            time.sleep(.25)
            subprocess.run([sys.executable,'-B',str(root/'independent_outer_dual.py'),name],check=True)
            done.add(name)
    if len(done)<len(tags):time.sleep(25)
print('All exported outer LPs reviewed.',flush=True)

