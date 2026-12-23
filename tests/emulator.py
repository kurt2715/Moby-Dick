"""Launch measurements for the isolated WhaleTest AVD with synthetic covers."""
import subprocess,re,statistics,time,json
def adb(*args):
    return subprocess.check_output(['adb','-s','emulator-5554',*args],text=True,timeout=30)
assert adb('emu','avd','name').splitlines()[0]=='WhaleTest'
pkg='local.mobydick.app'
assert len(re.findall('fixture-[0-9]+.jpg',adb('shell','run-as',pkg,'ls','databases/Covers')))==10000
cold=[];warm=[]
for _ in range(20):
    for samples in (cold,warm):
        if samples is warm:
            adb('shell','input','keyevent','HOME')
            time.sleep(.6)
        out=adb('shell','am','start','-W',*(['-S'] if samples is cold else []),pkg+'/.Shelf')
        assert 'Status: ok' in out,out
        samples.append(int(re.search(r'TotalTime: (\d+)',out)[1]))
        time.sleep(1)
mem=adb('shell','dumpsys','meminfo',pkg)
print(json.dumps(dict(cold=cold,resume=warm,cold95=sorted(cold)[18],resume95=sorted(warm)[18],pss_kb=int(re.search(r'TOTAL PSS:\s+(\d+)',mem)[1]))))
