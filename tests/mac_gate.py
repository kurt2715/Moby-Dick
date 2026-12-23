"""Check instrumented native Mac regression. A pass never authorizes release."""
import hashlib,json,math,sys
from pathlib import Path
base=Path('build/mac-ui')
data=json.loads((base/'report.json').read_text())
app=base/'WhaleUITest.app'
binary=app/'Contents/MacOS/WhaleUITest'
problems=[]
if data.get('sha256')!=hashlib.sha256(binary.read_bytes()).hexdigest():
    problems.append('Build fingerprint missing or mismatched')
if sum(p.stat().st_size for p in app.rglob('*') if p.is_file())>50_000_000:
    problems.append('Test bundle exceeds 50 MB')
limits=dict(cold_ms=1000,warm_ms=300,search_ms=50,isbn_ms=50,insert_ms=30,edit_ms=30,
            detail_ms=100,filter_ms=100,switch_ms=100,idle_footprint_MB=150,
            post_idle_footprint_MB=150,active_footprint_MB=250,scroll_FPS=60)
for key,limit in limits.items():
    sample=data['samples'].get(key,[])
    if not sample or (key.endswith('_ms') and len(sample)<20) or not all(isinstance(x,(float,int)) and math.isfinite(x) and x>0 for x in sample):
        problems.append(key+' missing, invalid or insufficient samples')
        continue
    if key=='scroll_FPS':
        value=min(sample)
        fail=value<limit
    else:
        value=sorted(sample)[math.ceil(.95*len(sample))-1]
        fail=value>limit
    print(f'{key} {value:.2f} (target {limit})')
    if fail:problems.append(key+' outside target')
cpu=data['samples'].get('idle_CPU_pct',[])
if not cpu or not all(math.isfinite(x) and x>=0 for x in cpu):problems.append('Idle CPU missing or invalid')
print('Manual review required for idle CPU (%):',cpu,'and absence of background services.')
if problems:sys.exit('\n'.join(problems))
