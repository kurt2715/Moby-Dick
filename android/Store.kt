package local.mobydick.app
import android.content.*
import android.database.sqlite.*
import android.graphics.*
import android.util.Base64
import org.json.*
import java.net.*
import java.io.*
import java.util.UUID
import java.time.LocalDate
import java.util.concurrent.Executors

typealias J=JSONObject
typealias A=JSONArray
fun J.s(k:String)=optString(k,"")
fun J.id()=s("id")
fun J.trades()=optJSONArray("trades")?:A()
fun A.rows()=(0 until length()).mapNotNull{optJSONObject(it)}
fun J.stock()=trades().rows().sumOf{it.optInt("count")*(if(it.s("kind") in listOf("买入","受赠"))1 else -1)}
fun J.unit(n:Int=stock()):String{
 val v=optInt("volumes",1)
 return if(v>1&&n%v==0)"${n/v} 套（$n 册）" else if(v>1)"$n 册" else "$n 本"
}
fun uid()=UUID.randomUUID().toString()
fun trade(n:Int=1)=J().put("kind","买入").put("count",n).put("id",uid()).put("date",LocalDate.now().toString())
fun fresh(state:String="pending")=J().put("trades",A()).put("id",uid()).put("status",state).put("volumes",1).put("state","未读").put("entered",System.currentTimeMillis())
private val han=lazy{android.icu.text.Transliterator.getInstance("Han-Latin; Latin-ASCII; Lower")}
private val traditional=lazy{android.icu.text.Transliterator.getInstance("Simplified-Traditional")}
private val simplified=lazy{android.icu.text.Transliterator.getInstance("Traditional-Simplified")}
fun J.index():String {
 val words=listOf("title","author","translator").map{s(it)}
 val py=if(android.os.Build.VERSION.SDK_INT>=29) runCatching {synchronized(han){
 words.joinToString(" "){val parts=han.value.transliterate(it).split(Regex("[^a-z0-9]+"))
 traditional.value.transliterate(it)+" "+simplified.value.transliterate(it)+" "+parts.joinToString("")+" "+parts.joinToString(""){w->w.take(1)}}
 }}.getOrDefault("") else ""
 return py+" "+trades().rows().joinToString(" "){it.s("date")+" "+it.s("platform")+" "+it.s("party")}+" "+listOf("title","author","translator","publisher","isbn","category","tags","description","country","included","state").joinToString(" "){s(it)}.lowercase()
}
fun J.hits(q:String):Boolean{
 val year=LocalDate.now().year
 val ts=trades().rows()
 var query=q
 if("未读" in query||"没读" in query){
   if(s("state").ifBlank{"未读"}!="未读")return false
   query=query.replace(Regex("未读|还?没读(过)?"),"")
 }
 val terms=listOf("京东","淘宝","当当","去年","今年","买","受赠","卖出","赠出").filter{it in query}
 if(terms.isNotEmpty()&&!ts.any{r->terms.all{t->when(t){
 "去年","今年"->r.s("date").startsWith((year-if(t=="去年")1 else 0).toString())
 "买","受赠","卖出","赠出"->t in r.s("kind")
 else->t in r.s("platform")
 }}})return false
 terms.forEach{query=query.replace(it,"")}
 return query.replace(Regex("[的在我了书购 ]"),"") in index()
}
class Store(val ctx:Context){
 val db=ctx.openOrCreateDatabase("library.sqlite",0,null)
 val covers=File(ctx.getDatabasePath("library.sqlite").parentFile,"Covers").also{it.mkdirs()}

 init{
   ctx.assets.open("library.sql").bufferedReader().use{it.readText()}.lines().joinToString("\n"){it.substringBefore("--")}.split(';').map{it.trim()}.filter{it.isNotEmpty()}.forEach{db.rawExec(it)}
 }
 fun file(k:String):File{require(k.matches(Regex("[a-zA-Z0-9_-]+")));return File(covers,"$k.jpg")}
 fun query(sql:String,vararg a:String):List<String> = db.rawQuery(sql,a).use{c->buildList{while(c.moveToNext())add(c.getString(0))}}
 fun one(id:String)=query("select body from books where id=?",id).firstOrNull()?.let{J(it)}
 fun meta(k:String)=query("select value from meta where key=?",k).firstOrNull().orEmpty()
 fun set(k:String,v:String){db.execSQL("insert or replace into meta(key,value) values(?,?)",arrayOf(k,v))}
 fun tx(block:()->Unit){db.beginTransaction();try{block();db.setTransactionSuccessful()}finally{db.endTransaction()}}
 fun save(j:J,base:String?=null){
  if(!j.has("trades"))j.put("trades",A())
  tx{
   val prior=one(j.id())
   if(base!=null&&prior?.toString()!=base)error("资料已变化，请重新打开")
   val index=j.index()
   val old=query("select search from books where id=?",j.id()).firstOrNull().orEmpty()
   val alias=old.removePrefix(prior?.index().orEmpty()+" ")
   db.execSQL("insert or ignore into books(id,body,entered) values(?,'{}',0)",arrayOf(j.id()))
   db.execSQL("update books set body=?,search=?,entered=?,dirty=1,token=? where id=?",arrayOf(j.toString(),index+" "+alias,j.optLong("entered"),uid(),j.id()))
  }
 }
 fun call(arg:J):J{
  val ep=meta("endpoint")
  require(ep.matches(Regex("https://script.google.com/macros/s/[a-zA-Z0-9_-]+/exec"))&&meta("secret").isNotBlank()){"请先在设置配置云端"}
  val c=URL(ep).openConnection() as HttpURLConnection
  c.connectTimeout=12000;c.readTimeout=45000;c.doOutput=true;c.setRequestProperty("Content-Type","application/json")
  try{
   c.outputStream.use{it.write(arg.put("secret",meta("secret")).toString().toByteArray())}
   val r=J(c.inputStream.bufferedReader().use{it.readText()})
   if(r.has("error"))error(r.s("error").take(100))
   return r
  }finally{c.disconnect()}
 }
 fun receive(k:String,bytes:ByteArray){
  require(bytes.size<=500000&&BitmapFactory.decodeByteArray(bytes,0,bytes.size,BitmapFactory.Options().apply{inSampleSize=8})!=null)
  val tmp=File.createTempFile("img",".tmp",covers)
  tmp.writeBytes(bytes);check(tmp.renameTo(file(k)))
 }
 fun encode(b:Bitmap):String{
  val k=uid()
  var width=640
  while(width>=120){
   val scale=minOf(1f,width.toFloat()/maxOf(b.width,b.height))
   val out=ByteArrayOutputStream()
   Bitmap.createScaledBitmap(b,maxOf(1,(b.width*scale).toInt()),maxOf(1,(b.height*scale).toInt()),true).compress(Bitmap.CompressFormat.JPEG,86,out)
   if(out.size()<179000){receive(k,out.toByteArray());return k}
   width=width*3/4
  };error("图片过大")
 }
 fun fromBytes(bytes:ByteArray):String{
  val opt=BitmapFactory.Options().apply{inJustDecodeBounds=true}
  BitmapFactory.decodeByteArray(bytes,0,bytes.size,opt)
  require(opt.outWidth>0)
  opt.inJustDecodeBounds=false
  while(maxOf(opt.outWidth,opt.outHeight)/opt.inSampleSize.coerceAtLeast(1)>1600)opt.inSampleSize=opt.inSampleSize.coerceAtLeast(1)*2
  return encode(BitmapFactory.decodeByteArray(bytes,0,bytes.size,opt)!!)
 }
 fun sync(){
  for(page in 0 until 50){
   val push=A()
   db.rawQuery("select id,body,rev,token from books where dirty=1 and conflict is null limit 10",null).use{c->while(c.moveToNext()){
    val objectBody=J(c.getString(1))
    if(!objectBody.has("trades"))objectBody.put("trades",A())
    val body=objectBody.toString()
    val key=objectBody.s("coverKey")
    if(key.isNotBlank()&&meta("sent:$key")==""&&file(key).exists()&&key!=c.getString(0)){
      check(call(J().put("op","coverPut").put("key",key).put("base64",Base64.encodeToString(file(key).readBytes(),Base64.NO_WRAP))).optBoolean("ok"));set("sent:$key","1")
    }
    push.put(J().put("id",c.getString(0)).put("body",body).put("rev",c.getLong(2)).put("token",c.getString(3)))
   }}
   val r=call(J().put("op","sync").put("cursor",meta("cursor").toLongOrNull()?:0L).put("changes",push))
   tx{
    for(a in r.getJSONArray("acks").rows()){
     // If a second edit arrived in flight advance its base without clearing dirty.
     val sent=push.rows().firstOrNull{it.id()==a.id()&&it.s("token")==a.s("token")}?:continue
     db.execSQL("update books set rev=?,dirty=case when token=? then 0 else dirty end where id=? and rev=?",arrayOf(a.getLong("rev"),a.s("token"),a.id(),sent.getLong("rev")))
    }
    for(a in r.getJSONArray("conflicts").rows()+r.getJSONArray("changes").rows()){
     val body=J(a.getString("body"));require(body.id()==a.id())
     val rev=a.getLong("rev")
     db.execSQL("insert or ignore into books(id,body,entered)values(?,'{}',0)",arrayOf(a.id()))
     db.execSQL("update books set conflict=? where id=? and rev<? and dirty=1",arrayOf(a.toString(),a.id(),rev))
     db.execSQL("update books set body=?,search=?,entered=?,rev=? where id=? and rev<? and dirty=0 and conflict is null",arrayOf(body.toString(),body.index(),body.optLong("entered"),rev,a.id(),rev))
    }
    set("cursor",r.getLong("cursor").toString())
   }
   if(!r.optBoolean("more")&&push.length()<10)return
  }
 }
}
fun SQLiteDatabase.rawExec(sql:String){if(sql.startsWith("PRAGMA",true))rawQuery(sql,null).use{it.moveToFirst()} else execSQL(sql)}
