from pathlib import Path
import sqlite3, time
def sql(name):
    return Path('shared', name+'.sql').read_text()
db=sqlite3.connect(':memory:')
for name in ('schema','seed','bench'):
    db.executescript(sql(name))
statement=sql('search')
def search(q):
    return db.execute(statement,(q,2026)).fetchall()
assert db.execute('select count(*) from books').fetchone()[0]==10000
cases={'三体':('local',1),'三體':('local',1),'lcx':('local',1),
       '如何阅读一本书':('local',2),'9787536692930':('local',1),
       '去年京东买的未读书':('filter',1),'关于孤独的书':('enhance',None),
       '请推荐一本历史书':('enhance',None),'0000000000000':('local',None)}
for q,expected in cases.items():
    assert search(q)[0][:2]==expected,q
for q in ('三体','测试图书9999','去年京东买的未读书','关于孤独的书','不存在的书'):
    times=[]
    for _ in range(100):
        start=time.perf_counter()
        search(q)
        times.append((time.perf_counter()-start)*1000)
    p95=sorted(times)[94]
    print(q, 'SQL p95 %.2f ms'%p95)
    assert p95<=50

# Backdated purchases added today should appear first.
db.execute("INSERT INTO books(id,title,author,isbn,acquired,entered_at) VALUES(10001,'新入库','作者','','1990',9999999999)")
assert search('')[0][1]==10001
