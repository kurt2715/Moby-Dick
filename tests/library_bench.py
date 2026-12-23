"""Generate a private synthetic SQLite fixture matching the installed apps. No user data."""
import sqlite3,time,json,statistics,sys,os,random,uuid
from pathlib import Path
from PIL import Image,ImageDraw
random.seed(2715)
base=Path(sys.argv[1]);base.mkdir(parents=True,exist_ok=True)
db=sqlite3.connect(base/'library.sqlite')
db.executescript(Path('shared/library.sql').read_text())
assert not db.execute('select count(*) from books').fetchone()[0]
covers=base/'Covers';covers.mkdir(exist_ok=True)
def make(n):
    id='fixture-%05d'%n
    isbn=f'978{n:09d}'
    isbn+=str(-sum(int(c)*(1+2*(i%2)) for i,c in enumerate(isbn))%10)
    t=dict(kind='买入',date='2025-12-01',platform='京东',count=1,party='',id=id+'t')
    title=['白鲸','百年孤独','三体','如何阅读一本书'][n] if n<4 else '藏书测试第%d卷'%n
    author=['梅尔维尔','马尔克斯','刘慈欣','艾德勒'][n] if n<4 else '作者%d'%(n%3000)
    book=dict(id=id,title=title,author=author,country='中国',publisher='出版社%d'%(n%500),translator='',published='2025-12',isbn=isbn,description='合成图书资料，用于性能回归、列表检索和翻页。'*5,category=['文学','历史','哲学','科技'][n%4],tags='标签%d'%(n%1000),volumes=1,state=['未读','在读','已读'][n%3],status='library',coverKey=id,entered=1770000000000-n*1000,trades=[t]+([dict(t,id=id+'s',kind='受赠')] if n%2==0 else []))
    return (id,json.dumps(book,ensure_ascii=False),title+' '+author+' '+isbn+' '+book['publisher']+' '+book['tags']+(' lcx liucixin 三體 santi' if n==2 else ''),book['entered'])
db.executemany('insert into books(id,body,search,entered) values(?,?,?,?)',(make(n) for n in range(10000)))
db.commit()
def bench(label,f,limit):
    results=[]
    for i in range(100):
        t=time.perf_counter();f(i);results.append((time.perf_counter()-t)*1000)
    p95=sorted(results)[94]
    print(label,'P95 %.2f ms'%p95,flush=True)
    assert p95<=limit
bench('SQLite 10k substring',lambda i:db.execute("select body from books where instr(search,?) order by entered desc limit 80",('第99%d卷'%i,)).fetchall(),50)
def write(i):
    db.execute('insert into books(id,body,search,entered) values(?,?,?,?)',make(12000+i));db.commit()
bench('SQLite insert',write,30)
def update(i):
    db.execute('update books set dirty=1,token=? where id=?',(uuid.uuid4().hex,'fixture-%05d'%(12000+i)));db.commit()
bench('SQLite update',update,30)
db.execute("delete from books where id>='fixture-12000'");db.commit()
assert db.execute('select count(*) from books').fetchone()[0]==10000
db.close()
for n in range(10000):
    im=Image.new('RGB',(180,260),tuple(random.randrange(35,183) for _ in range(3)))
    d=ImageDraw.Draw(im);d.ellipse((40,50,140,150),outline='white',width=4);d.text((50,180),'TEST  %05d'%n,fill='white')
    im.save(covers/('fixture-%05d.jpg'%n),quality=78)
print('10k covers ready')
