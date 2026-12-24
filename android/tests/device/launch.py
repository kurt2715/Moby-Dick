"""Launch measurements on Pixel using the isolated synthetic package."""
import subprocess,re,statistics,time,json
def adb(*args):
    return subprocess.check_output(['adb','-d',*args],text=True,timeout=30)
pkg='local.mobydick.validationv1'
cold=[];warm=[]
for _ in range(20):
    for samples in (cold,warm):
        if samples is warm:
            assert any(pkg in x for x in adb('shell','dumpsys','window').splitlines() if 'mCurrentFocus=' in x)
            adb('shell','input','keyevent','HOME')
            time.sleep(.6)
        out=adb('shell','am','start','-W',*(['-S'] if samples is cold else []),pkg+'/local.mobydick.app.Shelf')
        assert 'Status: ok' in out,out
        assert 'Activity: '+pkg in out and ('LaunchState: COLD' in out if samples is cold else 'LaunchState: HOT' in out or 'LaunchState: WARM' in out),out
        samples.append(int(re.search(r'TotalTime: (\d+)',out)[1]))
        time.sleep(1)
mem=adb('shell','dumpsys','meminfo',pkg)
print(json.dumps(dict(cold=cold,resume=warm,cold95=sorted(cold)[18],resume95=sorted(warm)[18],pss_kb=int(re.search(r'TOTAL PSS:\s+(\d+)',mem)[1]))))
