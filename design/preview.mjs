// 仅供本机交互原型。限制上游为公开豆瓣图书条目及其封面。
import {createServer} from 'node:http'
import {readFile} from 'node:fs/promises'
const port=41783, host='127.0.0.1:'+port, cache=new Map()
let blockedUntil=0
async function load(url,cover=false){
 if(Date.now()<blockedUntil)throw Error('豆瓣限流，30 分钟后再试')
 const signal=AbortSignal.timeout(12000)
 for(let n=0;n<4;n++){
  const r=await fetch(url,{signal,redirect:'manual',headers:cover?{Referer:'https://book.douban.com/'}:{}})
  if([403,418,429].includes(r.status)){
   blockedUntil=Date.now()+1800000
   throw Error('豆瓣限流，30 分钟后再试')
  }
  if(r.status>=300&&r.status<400&&!cover){
   const next=new URL(r.headers.get('location'),url)
   if(next.origin==='https://book.douban.com'&&/^\/subject\/\d+\/?$/.test(next.pathname)){url=next.href;continue}
  }
  if(!r.ok)throw Error('未取得豆瓣数据，请检查链接或稍后重试')
  return r
 }
 throw Error('未找到豆瓣条目')
}
async function lookup(key){
 if(cache.has(key))return cache.get(key)
 const r=await load('https://book.douban.com/'+key+'/')
 const html=await r.text()
 const meta=k=>html.match(new RegExp('<meta[^>]+property=["\']'+k+'["\'][^>]+content=["\']([^"\']+)','i'))?.[1]||''
 const url=meta('og:url'),isbn=meta('book:isbn').replace(/-/g,''),image=meta('og:image')
 if(!/^https:\/\/book\.douban\.com\/subject\/\d+\/?$/.test(url)||!isbn)throw Error('豆瓣条目缺少可核对的 ISBN')
 if(key.startsWith('isbn/')&&key.slice(5)!==isbn)throw Error('ISBN 不一致，请手动核对')
 const clean=s=>(s||'').replace(/<[^>]+>/g,' ').replace(/&amp;/g,'&').replace(/\s+/g,' ').trim()
 const info=html.split('<div id="info">')[1]?.split('</div>')[0]||''
 const lines=info.split(/<br\s*\/?>/i).map(clean)
 const field=label=>lines.find(l=>l.startsWith(label))?.slice(label.length).replace(/^\s*[:：]\s*/,'')||''
 const author=clean(meta('book:author'))||field('作者')
 const result={url,isbn,details:{title:clean(meta('og:title')),author:author.replace(/^\[[^\]]+\]\s*/,''),country:author.match(/^\[([^\]]+)\]/)?.[1]||'',translator:field('译者'),publisher:field('出版社'),published:field('出版年')||field('出版时间')}}
 if(/^https:\/\/img\d+\.doubanio\.com\/view\/subject\/[a-z]+\/public\/s\d+\.(jpg|png|webp)$/.test(image)){
  try{
   const pic=await load(image,true)
   const mime=pic.headers.get('content-type')?.split(';')[0]
   if(/^image\/(jpeg|png|webp)$/.test(mime)){
    const buf=Buffer.from(await pic.arrayBuffer())
    if(buf.length<8000000)result.photo='data:'+mime+';base64,'+buf.toString('base64')
   }
  }catch{ /* 链接仍可独立保存 */ }
 }
 if(result.photo){if(cache.size>=20)cache.delete(cache.keys().next().value);cache.set(key,result)}
 return result
}
createServer(async(req,res)=>{
 res.setHeader('Cross-Origin-Resource-Policy','same-origin')
 if(req.headers.host!==host||req.method!=='GET'){res.writeHead(403).end();return}
 if(req.url==='/'||req.url==='/index.html'){
  res.setHeader('Content-Type','text/html;charset=utf-8')
  return res.end(await readFile(new URL('index.html',import.meta.url)))
 }
 const m=req.url.match(/^\/lookup\/(isbn\/\d{13}|subject\/\d{1,15})$/)
 if(!m||req.headers['x-preview']!=='whale'){res.writeHead(404).end();return}
 res.setHeader('Content-Type','application/json')
 try{res.end(JSON.stringify(await lookup(m[1])))}
 catch(e){res.end(JSON.stringify({error:e.message}))}
}).listen(port,'127.0.0.1',()=>console.log('http://'+host))
