from pathlib import Path
import hashlib,json,sys
D=Path(__file__).resolve().parent
p=D/'qcrm_battery_subspace.py'
assert hashlib.sha256(p.read_bytes()).hexdigest()=='16ac68c2a461f032cbe0d499892d8fb75977c98b86bdb271d380cddc21387c4b'
text=p.read_text()
pat="parent=MY/'candidate/native_primal.npy'"
assert text.count(pat)==1
parent=(D/'reserve_G2/native_primal.npy') if (D/'reserve_G2/outcome.json').is_file() else (D/'candidate/native_primal.npy')
print('running battery subspace with',parent,flush=True)
text=text.replace(pat,'parent=Path('+repr(str(parent))+')')
namespace={'__file__':__file__,'__name__':'__main__'}
exec(compile(text,str(p),'exec'),namespace)
