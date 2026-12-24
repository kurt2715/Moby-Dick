package local.mobydick.app
import android.app.*
import android.content.*
import android.net.*
import android.widget.*
import android.util.Base64


fun doubanSubject(text:String):String?{
 val id=Regex("""https?://book[.]douban[.]com/subject/([0-9]{1,15})/?(?:[?#].*)?""").matchEntire(text.trim())?.groupValues?.get(1)?:return null
 return "https://book.douban.com/subject/$id/"
}
fun Shelf.browser(link:String){runCatching{startActivity(Intent(Intent.ACTION_VIEW,Uri.parse(link)))}.onFailure{toast("没有可用浏览器")}}
fun publicBook(j:J)=J().apply{for(k in listOf("id","title","author","translator","publisher","isbn","category","tags","description","state"))put(k,j.s(k).take(500))}
data class SmartResult(val answer:String,val ids:List<String>,val words:List<String>){
 val label get()=if(ids.isEmpty()&&words.isNotEmpty())"关键词相关" else "智能查询"
}
fun smartResult(r:J,candidates:Set<String>):SmartResult{
 fun values(key:String):List<String>{
  val a=r.optJSONArray(key)?:return emptyList()
  return (0 until a.length()).map{a.optString(it).trim()}.filter{it.isNotEmpty()}.distinct()
 }
 val ids=values("ids").filter{it in candidates}
 val words=if(ids.isEmpty())values("keywords").take(6).map{it.lowercase()} else emptyList()
 return SmartResult(r.s("answer"),ids,words)
}
fun subjectTerm(term:String)=term.replace(Regex("请帮我|帮我|列出|查找|查询|所有|哪些|我有|关于|推荐|一下|的书籍|的书|[？?]"),"").trim()
fun referenceTerms(term:String)=if(subjectTerm(term)=="工具书")listOf("工具书","词典","辞典","字典","百科全书","年鉴","图鉴","辞海","手册","词汇表") else emptyList()
fun searchFailure(e:Throwable):String=when(e){
 is java.net.SocketTimeoutException->"Google 服务响应超时"
 is java.net.UnknownHostException->"无法解析 Google 服务地址"
 is java.net.SocketException,is java.io.EOFException->"连接 Google 服务时中断，重试后仍未完成"
 is java.io.IOException->"无法连接 Google 服务"
 is IllegalStateException,is IllegalArgumentException->e.message?:"Google 服务请求失败"
 else->"智能查询结果解析失败"
}
fun <T> readSearch(action:()->T):T{
 try{return action()}catch(e:java.io.IOException){
  if(e !is java.net.SocketException && e !is java.io.EOFException)throw e
  Thread.sleep(350)
  return action()
 }
}
fun Shelf.ask(term:String,current:List<J>,statusWhere:String,done:(Result<SmartResult>)->Unit){
 val rows=current.take(30)
 searchWorker.execute{
  val result=runCatching{
   val subject=subjectTerm(term)
   val candidates=when{
    rows.isNotEmpty()->rows
    term.contains("推荐")&&subject.isEmpty()->store.query("select body from books where $statusWhere order by entered desc limit 30").map{J(it)}
    subject.isNotBlank()->store.query("select body from books where $statusWhere and instr(search,?)>0 order by entered desc limit 30",subject).map{J(it)}
    else->emptyList()
   }
   val request=J().put("op","ai").put("task",if(term.contains("推荐")&&candidates.isNotEmpty())"recommend" else "search").put("query",term).put("books",A(candidates.map{publicBook(it)}))
   val r=readSearch{store.call(request)}
   smartResult(r,candidates.map{it.id()}.toSet())
  }
  runOnUiThread{done(result)}
 }
}
fun Shelf.lookup(j:J,replace:Boolean){
 val r=store.call(J().put("op","lookup").put("isbn",j.s("isbn")).put("subject",j.s("douban")))
 if(j.s("isbn").isNotBlank()&&r.s("isbn").isNotBlank())require(isbn(j.s("isbn"))==isbn(r.s("isbn"))){"ISBN 不一致"}
 for(k in names.keys)if(j.s(k).isBlank()&&r.s(k).isNotBlank())j.put(k,r.s(k))
 if(r.s("base64").isNotEmpty()&&(replace||j.s("coverKey").isEmpty())){
  j.put("coverKey",store.fromBytes(Base64.decode(r.s("base64").substringAfter(','),0))).put("source","豆瓣")
 }else if(r.s("base64").isBlank()&&(replace||j.s("coverKey").isEmpty())){
  runCatching{
   val u=java.net.URL(r.s("url"))
   require(u.protocol=="https"&&u.host.endsWith(".doubanio.com"))
   val c=u.openConnection() as java.net.HttpURLConnection
   c.instanceFollowRedirects=false;c.connectTimeout=8000;c.readTimeout=10000
   c.setRequestProperty("Referer","https://book.douban.com/")
   try{
    val bytes=java.io.ByteArrayOutputStream()
    c.inputStream.use{input->val buf=ByteArray(8192);while(true){val n=input.read(buf);if(n<0)break;require(bytes.size()+n<=8000000);bytes.write(buf,0,n)}}
    j.put("coverKey",store.fromBytes(bytes.toByteArray())).put("source","豆瓣")
   }finally{c.disconnect()}
  }
 }
 require(r.s("title").isNotEmpty()||r.s("base64").isNotEmpty()||r.s("douban").isNotEmpty()){"未找到匹配资料"}
 j.remove("lookup")
}
fun Shelf.syncStatus(message:String){
 runOnUiThread{syncMessage=message;syncLabel?.text=message}
}
fun Shelf.sync(manual:Boolean=false){
 if(isDestroyed)return
 if(!busy.compareAndSet(false,true)){resync.set(true);if(manual)toast("同步进行中");return}
 bg(true){
  try{
   if(!googleReady()){if(manual)toast("请先在设置中登录 Google");return@bg}
   syncStatus("正在连接 Google…")
   var previous=store.meta("cursor").toLongOrNull()?:0
   store.sync{cursor->
    syncStatus("正在同步 · 已处理至第 $cursor 条")
    if(cursor!=previous)runOnUiThread{if(!isDestroyed&&!nested)refreshCatalog?.invoke()}
    previous=cursor
   }

   var updates=false
   for(body in store.query("select body from books where body like '%lookup%'")){
    val j=J(body);if(!j.optBoolean("lookup")||j.s("status")=="trash")continue
    val base=j.toString()
    runCatching{
      lookup(j,false)
      if(j.s("status")!="pending"){
       val original=J(base)
       for(k in listOf("title","author","isbn","translator","country","publisher","published"))
        if(original.s(k).isNotEmpty())j.put(k,original.s(k))
      }
      store.save(j,base);updates=true
    }
   }
   if(updates)store.sync()
   val pending=store.query("select count(*) from books where dirty=1").first()
   val count=store.query("select count(*) from books").first()
   val conflicts=store.query("select count(*) from books where conflict is not null").first()
   val summary="本地 $count 条 · 待上传 $pending 条 · 冲突 $conflicts 条"
   syncStatus(if(pending=="0"&&conflicts=="0")"已同步 · "+java.time.LocalTime.now().format(java.time.format.DateTimeFormatter.ofPattern("HH:mm")) else "仍有记录待处理")
   runOnUiThread{if(!isDestroyed&&page=="设置"&&!nested){if((conflicts!="0"||pending!="0")&&manual)home() else countsLabel?.text=summary}
    if(manual)toast(summary);if(updates&&!nested&&!isDestroyed)refreshCatalog?.invoke()}
  }catch(e:Exception){
    val msg="同步失败："+when(e){
     is java.net.SocketTimeoutException->"连接超时，请检查网络后重试"
     is java.io.IOException->"无法连接 Google，请检查网络"
     is IllegalStateException->e.message
     else->e.javaClass.simpleName
    }
    syncStatus(msg)
    if(manual)toast(msg)}
  finally{busy.set(false);if(resync.getAndSet(false))runOnUiThread{sync()}}
 }
}
fun Shelf.settings(panel:LinearLayout){
 val v=settingsContent(panel)
 val status=countsLabel!!
 bg{
  val n=store.query("select count(*) from books where dirty=1").first()
  val count=store.query("select count(*) from books").first()
  val conflicts=store.query("select id from books where conflict is not null")
  runOnUiThread{status.text="本地 $count 条 · 待上传 $n 条 · 冲突 ${conflicts.size} 条"
    conflicts.forEach{id->v.add(button("处理冲突 $id"){
     bg{
      val json=store.query("select conflict from books where id=?",id).first()
      val remote=J(json);val local=store.one(id)!!
      runOnUiThread{
       fun resolve(useRemote:Boolean){bg{
        store.tx{
         check(store.one(id).toString()==local.toString())
         val j=if(useRemote)J(remote.getString("body"))else local
         store.db.execSQL("update books set body=?,search=?,entered=?,rev=?,dirty=?,token=?,conflict=null where id=? and conflict=?",arrayOf(j.toString(),j.index(),j.optLong("entered"),remote.getLong("rev"),if(useRemote)0 else 1,uid(),id,json))
        }
        runOnUiThread{home()}
       }}
       AlertDialog.Builder(this).setTitle("选择保留记录").setMessage("本机\n"+local.toString(2)+"\n云端\n"+J(remote.getString("body")).toString(2)).setPositiveButton("本机"){_,_->resolve(false)}.setNegativeButton("云端"){_,_->resolve(true)}.show()
      }
     }
    })}
  }
 }
}
fun Shelf.updateCheck(){
 toast("正在检查 GitHub Releases")
 bg(true){
  val url="https://github.com/kurt2715/Moby-Dick/releases"
  val c=java.net.URL("https://api.github.com/repos/kurt2715/Moby-Dick/releases/latest").openConnection() as java.net.HttpURLConnection
  try{
   c.connectTimeout=8000;c.readTimeout=12000
   if(c.responseCode==404){toast("暂无正式发布版本");return@bg}
   check(c.responseCode==200){"GitHub 更新检查失败（${c.responseCode}）"}
   val release=J(c.inputStream.bufferedReader().use{it.readText()})
   val name=release.getString("tag_name")
   val local=packageManager.getPackageInfo(packageName,0).versionName
   if(!newerVersion(name,local.orEmpty())){
    toast("已是最新版本 · $local")
    return@bg
   }
   val apk=release.getJSONArray("assets").rows().map{it.s("browser_download_url")}.firstOrNull{it.startsWith("$url/download/$name/")&&it.endsWith(".apk")}
   runOnUiThread{if(!isDestroyed)warn("可更新到 $name · 本机 $local",release.s("body").take(600)+"\n\n前往 GitHub 获取更新？"){browser(apk?:"$url/latest")}}
  }finally{c.disconnect()}
 }
}
