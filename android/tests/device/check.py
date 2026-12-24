"""Verify measured timings and release inputs before publishing."""
import hashlib,json,math,zipfile
from pathlib import Path
base=Path('build/pixelV1')
apk=Path('build/Moby-Dick-Android.apk')
def check(ok,msg):
    if not ok:raise SystemExit(msg)
def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()
lines=(base/'sha256.txt').read_text().splitlines()
check({line.split(maxsplit=1)[1] for line in lines}=={str(apk),str(base/'measure.apk'),str(base/'classes.dex')},'Missing build fingerprints')
for line in lines:
    sha,filename=line.split(maxsplit=1)
    check(digest(Path(filename))==sha,'Build mismatch '+filename)
check(apk.stat().st_size <= 40_000_000,'APK too large')
with zipfile.ZipFile(apk) as f,zipfile.ZipFile(base/'measure.apk') as measured:
    check('assets/deployment.txt' not in f.namelist(),'Private configuration')
    check(f.read('classes.dex')==measured.read('classes.dex'),'Different bytecode')
for report in ('launch.json','instrument.log'):
    check((base/report).stat().st_mtime>=apk.stat().st_mtime,'Stale '+report)
launch=json.loads((base/'launch.json').read_text())
result=(base/'instrument.log').read_text()
check('INSTRUMENTATION_CODE: -1' in result,'Incomplete device test')
data=json.loads(next(s.split('report=',1)[1] for s in result.splitlines() if s.startswith('INSTRUMENTATION_RESULT: report=')))
data.update(cold=launch['cold'],resume=launch['resume'])
fail=[]
for k,limit in dict(cold=1500,resume=500,search=80,insert=50,edit=50,detail=150,filter=150,switch=150,scan=100).items():
    samples=data[k]
    check(len(samples)>=20 and all(math.isfinite(v) and v>0 for v in samples),'Not enough valid measurements '+k)
    p=sorted(samples)[math.ceil(.95*len(samples))-1]
    print(k,round(p,3),limit)
    if p>limit:fail.append(k)
for k,limit in dict(idle_MB=120,post_idle_MB=120,idle_30s_MB=120,idle_60s_MB=120,active_MB=200,fps=60).items():
    v=data[k] if k!='active_MB' else max(data[k])
    print(k,round(v,3),limit)
    if not (math.isfinite(v) and (v>=limit if k=='fps' else 0<v<=limit)):fail.append(k)
print('Review idle CPU and service absence:',data['idle_CPU'])
check(not fail,'Out of target: '+str(fail))
