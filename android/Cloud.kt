package local.mobydick.app
import android.app.*
import android.content.*
import android.net.*
import android.widget.*
import android.util.Base64


fun Shelf.browser(link:String){runCatching{startActivity(Intent(Intent.ACTION_VIEW,Uri.parse(link)))}.onFailure{toast("没有可用浏览器")}}
fun publicBook(j:J)=J().apply{for(k in listOf("id","title","author","translator","publisher","isbn","category","tags","description","state"))put(k,j.s(k).take(500))}
fun Shelf.ask(term:String,current:List<J>,id:Int){
 if(term.isBlank())return toast("在搜索框中输入问题")
 toast("正在智能查询")
 bg(true){
  val rows=if(current.isEmpty())store.query("select body from books where body like '%library%' order by entered desc limit 30").map{J(it)}else current.take(30)
  val r=store.call(J().put("op","ai").put("task","search").put("query",term).put("books",A(rows.map{publicBook(it)})))
  val ids=r.optJSONArray("ids")?:A()
  val keys=r.optJSONArray("keywords")?:A()
  val keywords=(0 until keys.length()).map{keys.optString(it).lowercase()}.filter{it.isNotBlank()}.take(6)
  val extra=if(keywords.isEmpty())emptyList()else store.query("select body from books where body like '%library%' and ("+keywords.joinToString(" or "){"instr(search,?)>0"}+") order by entered desc limit 30",*keywords.toTypedArray()).map{J(it)}
  val matches=(rows.filter{j->(0 until ids.length()).any{ids.optString(it)==j.id()}}+extra).distinctBy{it.id()}.filter{it.s("status")=="library"}
  runOnUiThread{
   if(id!=gen||isDestroyed)return@runOnUiThread
   val dialog=Dialog(this);val v=box();v.add(label("白鲸助手 · 本次参考 ${rows.size} 条",17,true));v.add(label(r.s("answer")))
   matches.forEach{b->v.add(button(b.s("title")){dialog.dismiss();detail(b)})}
   dialog.setContentView(scroll(v));dialog.show()
  }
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
   if(!googleReady()){if(manual)toast("未配置同步服务");return@bg}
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
   syncStatus(if(pending=="0"&&conflicts=="0")"已同步 · $count 条" else "仍有记录待处理")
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
 val v=box();panel.add(scroll(v))
 val status=label("读取本地状态…");countsLabel=status
 v.add(status)
 syncLabel=label(syncMessage,13);v.add(syncLabel!!)
 v.add(button("立即同步",true){sync(true)})
 v.add(button("回收站"){page="回收站";home()})
 v.add(button("检查 GitHub 更新"){updateCheck()})
 googleSettings(v)
 bg{
  val n=store.query("select count(*) from books where dirty=1").first()
  val conflicts=store.query("select id from books where conflict is not null")
  runOnUiThread{status.text="待上传 $n 条 · 冲突 ${conflicts.size} 条"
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
   val release=J(c.inputStream.bufferedReader().use{it.readText()})
   val name=release.getString("tag_name")
   val local=packageManager.getPackageInfo(packageName,0).versionName
   val apk=release.getJSONArray("assets").rows().map{it.s("browser_download_url")}.firstOrNull{it.startsWith("$url/download/")&&it.endsWith(".apk")}
   runOnUiThread{if(!isDestroyed)warn("正式版 $name · 本机 $local",release.s("body").take(600)+"\n\n前往 GitHub 获取更新？"){browser(apk?:"$url/latest")}}
  }finally{c.disconnect()}
 }
}
fun Shelf.batch(books:List<J>){
 if(books.isEmpty())return toast("当前页无图书")
 val content=box();val dialog=Dialog(this)
 content.setPadding(dp(14),dp(12),dp(14),dp(10))
 content.add(label("批量编辑 · 当前页",18,true))
 val category=field("替换分类（留空保留）")
 val tags=field("追加标签（逗号分隔）")
 val states=listOf("不修改阅读状态","未读","在读","已读","暂停","弃读")
 val spinner=Spinner(this).apply{adapter=ArrayAdapter(this@batch,android.R.layout.simple_spinner_dropdown_item,states)}
 content.add(category);content.add(tags);content.add(spinner)
 val checkboxes=books.map{b->CheckBox(this).apply{text=b.s("title")+"  "+b.s("isbn")}}
 val select=CheckBox(this).apply{text="全选本页";setOnCheckedChangeListener{_,all->checkboxes.forEach{it.isChecked=all}}}
 content.add(select);content.add(scroll(box().apply{checkboxes.forEach{add(it)}}),-1,0,1f)
 content.add(button("预览修改",true){
  val selected=books.filterIndexed{i,_->checkboxes[i].isChecked}
  val cat=category.text.toString().trim()
  val add=tags.text.toString().trim()
  val state=spinner.selectedItemPosition
  if(selected.isEmpty()||(state==0&&add.isBlank()&&cat.isBlank()))toast("请选择图书并填写修改内容")
  else warn("修改 ${selected.size} 条","分类：${cat.ifBlank{"保留"}}\n标签追加：${add.ifBlank{"无"}}\n${states[state]}\n"+selected.joinToString("\n"){it.s("title")}){
   bg{
    store.tx{
     selected.forEach{old->
      val j=J(old.toString())
      if(state!=0)j.put("state",states[state])
      if(cat.isNotBlank())j.put("category",cat)
      if(add.isNotBlank())j.put("tags",(j.s("tags")+","+add).split(',', '，').map{it.trim()}.filter{it.isNotEmpty()}.distinct().joinToString("，"))
      store.save(j,old.toString())
     }
    }
    runOnUiThread{dialog.dismiss();home();sync()}
   }
  }
 })
 dialog.setContentView(content);dialog.show();dialog.window?.setLayout(-1,-1)
}
