package local.mobydick.app
import android.app.*
import android.content.*
import android.net.*
import android.widget.*
import android.view.*
import android.util.Base64
import java.net.URL
import java.time.LocalDate
import java.io.ByteArrayOutputStream

val names=mapOf("title" to "书名","author" to "作者","country" to "国家","translator" to "译者","publisher" to "出版社","published" to "出版日期","isbn" to "ISBN","volumes" to "每套册数","included" to "附带书","category" to "分类","tags" to "标签","description" to "说明","douban" to "豆瓣链接","url" to "图片 URL")
fun Shelf.detail(j:J){
 nested=true
 val panel=startPage()
 val status=j.s("status")
 panel.add(box(true).apply{
  add(button("‹ 返回"){home()},-2)
  add(label(j.s("title").ifBlank{"书名待补全"},18,true),0,-2,1f)
  add(button("编辑",true){edit(j)},-2)
 })
 panel.add(scroll(box().apply{
  add(box(true).apply{
   add(FrameLayout(this@detail).apply{
    addView(cover(j,140),-1,-1)
    if(status=="library")addView(ReadingSeal(this@detail,j.s("state").ifBlank{"未读"}),FrameLayout.LayoutParams(dp(46),dp(44),Gravity.TOP or Gravity.END))
   },112,174)
   add(box().apply{
    if(status=="library")add(label("现存 "+j.unit(),17,true).apply{setTextColor(accent);background=round(card)})
    for(k in names.keys.drop(1).take(6))add(label(names[k]+"　"+j.s(k).ifBlank{"待核对"},13))
   },0,-2,1f)
  })
  if(j.optInt("volumes")>1)add(label("每套 "+j.s("volumes")+" 册"))
  for(k in listOf("included","tags","description"))if(j.s(k).isNotBlank())add(label(names[k]+"　"+j.s(k)))
  if(j.s("douban").startsWith("https://book.douban.com/subject/"))add(button("打开豆瓣"){browser(j.s("douban"))})
  if(status=="library"){
   add(label("流转记录",16,true))
   j.trades().rows().asReversed().forEach{r->add(label(r.s("date")+"  "+r.s("kind")+" "+j.unit(r.optInt("count"))+" "+r.s("platform")+" "+r.s("party"),14))}
  }
  if(status in listOf("wish","pending"))add(button("确认入库",true){warn("确认买入","新增 "+j.unit(j.optInt("volumes",1))){accept(listOf(j))}})
  if(status=="pending")add(button("移除暂存"){remove(j)})
  if(status=="trash")add(button("恢复"){val copy=J(j.toString()).put("status",j.s("previous").ifBlank{"library"});write(j,copy)})
 }))
}
fun Shelf.write(before:J?,j:J)=bg{store.save(j,before?.toString());runOnUiThread{home();sync()}}
fun Shelf.accept(rows:List<J>)=bg{
 store.tx{
 for(old in rows){
  val j=J(old.toString())
  val n=j.optInt("volumes",1)
  j.remove("entryEstimated");j.put("status","library").put("entered",System.currentTimeMillis()).put("trades",j.trades().put(trade(n)))
  store.save(j,old.toString())
 }}
 runOnUiThread{page="藏书";offset=0;q="";filter="全部";home();sync()}
}
fun Shelf.remove(j:J){warn("移至回收站","保留历史记录，可恢复"){write(j,J(j.toString()).put("previous",j.s("status")).put("status","trash"))}}
fun Shelf.edit(old:J,new:Boolean=false){
 val j=J(old.toString())
 val dialog=Dialog(this)
 val layout=box()
 val v=box()
 val fields=mutableMapOf<String,EditText>()
 val photo=FrameLayout(this)
 var photoRev=0
 fun refresh(){photo.removeAllViews();photo.addView(cover(j,110),-1,-1)}
 fun collect(){for((k,f)in fields)j.put(k,f.text.toString().trim())}
 fun selection(items:List<String>,value:String)=Spinner(this).apply{adapter=ArrayAdapter(this@edit,android.R.layout.simple_spinner_dropdown_item,items);setSelection(items.indexOf(value).coerceAtLeast(0))}
 val read=selection(listOf("未读","在读","已读","暂停","弃读"),j.s("state"))
 val trs=box()
 val lines=mutableListOf<()->J>()
 fun addTrade(t:J){
  val date=field("日期",t.s("date"));val amt=field("数量",t.s("count"));val from=field("平台",t.s("platform"));val who=field("交易对方",t.s("party"))
  val kind=selection(listOf("买入","受赠","赠出","卖出","遗失","丢弃"),t.s("kind").replace("送人","赠出"))
  trs.add(box(true).apply{add(date,0,-2,2f);add(kind,0,-2,2f);add(amt,0,-2,1f)})
  trs.add(box(true).apply{add(from,0,-2,1f);add(who,0,-2,1f)})
  lines.add{
   val n=amt.text.toString().toIntOrNull()?:0
   require(n>0&&n<1000000){"数量须为正整数"}
   if(date.text.isNotBlank()&&date.text.toString()!=t.s("date"))LocalDate.parse(date.text)
   require(n==t.optInt("count")||n%j.optInt("volumes",1)==0){"请填写整套册数"}
   t.put("kind",kind.selectedItem).put("count",n).put("platform",from.text.toString()).put("party",who.text.toString()).put("date",date.text.toString())
  }
 }
 fun commit(){
  try{
   collect()
   val n=j.s("volumes").ifBlank{"1"}.toInt();require(n in 1..9999)
   j.put("volumes",n).put("state",read.selectedItem)
   val code=j.s("isbn")
   if(code.isNotEmpty()&&code!=old.s("isbn"))j.put("isbn",isbn(code)?:error("ISBN 无效"))
   require(j.s("title").isNotBlank()||code.isNotEmpty()){"请输入书名或 ISBN"}
   j.put("trades",A(lines.map{it()}))
   require(j.stock()>=0||j.stock()==old.stock()){"现存数量不能为负数"}
   if(j.stock()>old.stock())j.put("entered",System.currentTimeMillis()).remove("entryEstimated")
   if((new||j.s("isbn")!=old.s("isbn"))&&j.s("isbn").isNotBlank()&&j.s("douban").isBlank())j.put("lookup",true)
   val saved=J(j.toString())
   bg{
    if(saved.s("isbn").isNotEmpty()&&(new||saved.s("isbn")!=old.s("isbn")))require(match(saved.s("isbn"))==null){"ISBN 已在库，请编辑原记录"}
    store.save(saved,if(new)null else old.toString())
    runOnUiThread{dialog.dismiss();home();sync()}
   }
  }catch(e:Exception){toast(e.message?:"检查输入")}
 }
 layout.add(box(true).apply{add(button("取消"){dialog.dismiss()},-2);add(label(if(new)"新增图书" else "编辑图书",17,true),0,-2,1f);add(button("保存",true){commit()},-2)})
 layout.add(scroll(v),-1,0,1f)
 v.setPadding(dp(12),0,dp(12),dp(24));v.add(photo,98,140);refresh()
 fun getPhoto(mode:String,data:Uri?=null){
  collect();val copy=J(j.toString());val rev=++photoRev
  toast("正在读取…")
  bg(true){
   if(mode=="豆瓣")lookup(copy,true)
   else{
    val stream=if(data!=null)contentResolver.openInputStream(data)!! else{
      val u=URL(copy.s("url"));require(u.protocol=="https")
      u.openConnection().apply{connectTimeout=8000;readTimeout=9000}.getInputStream()
    }
    val bytes=ByteArrayOutputStream()
    stream.use{val buf=ByteArray(8192);while(true){val n=it.read(buf);if(n<0)break;bytes.write(buf,0,n);require(bytes.size()<12000000)}}
    copy.put("coverKey",store.fromBytes(bytes.toByteArray()))
   }
   runOnUiThread{
    if(dialog.isShowing&&rev==photoRev&&(fields["isbn"]!!.text.isBlank()||fields["isbn"]!!.text.toString().trim()==copy.s("isbn"))){
     for((k,f)in fields)if(f.text.isBlank()&&copy.s(k).isNotEmpty())f.setText(copy.s(k))
     j.put("coverKey",copy.s("coverKey")).put("source",mode);refresh()
     toast("已预览，保存后生效")
    }
   }
  }
 }
 v.add(box(true).apply{
  add(button("上传封面"){result={getPhoto("上传",it)};startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).setType("image/*"),2)},-2)
  add(button("图片 URL"){getPhoto("网址")},-2)
  add(button("豆瓣获取"){getPhoto("豆瓣")},-2)
 })
 for((k,name)in names){
   val f=field(name,j.s(k));fields[k]=f
   if(k=="description"){f.isSingleLine=false;f.minLines=3}
   v.add(box(true).apply{add(label(name,13),80);add(f,0,-2,1f)})
 }
 v.add(button("Gemini 建议分类、标签与说明"){
  collect();val arg=J().put("op","ai").put("task","enrich").put("query","为这本书推荐分类、标签和简介").put("books",A().put(publicBook(j)))
  bg(true){val r=store.call(arg).getJSONObject("suggestion")
   runOnUiThread{if(dialog.isShowing)warn("确认建议",r.toString(2)){for(k in listOf("category","tags","description"))if(r.s(k).isNotBlank())fields[k]?.setText(r.s(k))}}
  }
 })
 v.add(label("阅读状态"));v.add(read)
 if(j.s("status")=="library"){
 v.add(label("流转记录 · 数量按册填写",16,true));v.add(trs)
 if(new)addTrade(trade()) else j.trades().rows().forEach{addTrade(it)}
 v.add(button("＋ 新增记录"){addTrade(trade(fields["volumes"]!!.text.toString().toIntOrNull()?:1))})
 }
 if(!new&&j.s("status")!="trash")v.add(button("移至回收站"){dialog.dismiss();remove(old)})
 dialog.setContentView(layout);dialog.show();dialog.window?.setLayout(-1,-1)
}
fun Shelf.match(code:String)=store.query("select body from books where body like ?", "%$code%").map{J(it)}.firstOrNull{it.s("status")!="trash"&&isbn(it.s("isbn"))==code}
fun Shelf.scan(panel:LinearLayout){
 val hint=label("将 ISBN 条码或二维码置于画面内",14)
 val input=field("手动输入 ISBN")
 var last=""
 fun stage(raw:String){
  val code=isbn(raw)?:return toast("ISBN 校验失败")
  if(code==last)return
  last=code
  panel.performHapticFeedback(1)
  bg{
   val existing=match(code)
   if(existing!=null){
    runOnUiThread{hint.text="已跳过 "+existing.s("title")+" · "+existing.unit()+"，点击查看"
     hint.setOnClickListener{
       if(existing.s("status")=="library")AlertDialog.Builder(this).setTitle(existing.s("title")).setMessage("当前"+existing.unit()+"。是否增加副本？").setNeutralButton("查看"){_,_->detail(existing)}.setPositiveButton("确认增加"){_,_->accept(listOf(existing))}.setNegativeButton("跳过",null).show()
       else detail(existing)
      }
    }
   }else{
    store.save(fresh().put("isbn",code).put("lookup",true))
    runOnUiThread{hint.setOnClickListener(null);hint.text="$code · 已暂存";sync()}
   }
  }
 }
 scanner=Scanner(this,{hint.text=it},{stage(it)})
 panel.add(scanner!!,-1,0,1f)
 panel.add(hint);panel.add(input)
 panel.add(box(true).apply{
  add(button("拍照识别"){captureBook()},-2)
  add(button("补光"){scanner?.flash()},-2)
  add(button("暂存"){last="";stage(input.text.toString())},-2)
  add(button("结束扫描",true){page="待确认";home()},-2)
 })
 if(checkSelfPermission("android.permission.CAMERA")!=0)requestPermissions(arrayOf("android.permission.CAMERA"),1)
}
fun Shelf.captureBook(){
 val image=scanner?.bitmap?:return toast("相机尚未就绪")
 scanner?.stop()
 val types=RadioGroup(this)
 val coverType=RadioButton(this).apply{text="封面";id=View.generateViewId()}
 types.addView(coverType);types.addView(RadioButton(this).apply{text="版权页";id=View.generateViewId()})
 types.check(coverType.id)
 val dialog=AlertDialog.Builder(this).setTitle("识别封面或版权页").setView(types).setMessage("确认将本帧上传至个人服务端，交由 Gemini 识别图书信息？仅在确认后存入待确认清单。")
 .setNegativeButton("取消",null)
 .setPositiveButton("上传并识别"){_,_->
  val isCover=types.checkedRadioButtonId==coverType.id
  toast("正在识别图片")
  bg(true){
   val out=ByteArrayOutputStream()
   image.compress(android.graphics.Bitmap.CompressFormat.JPEG,90,out)
   require(out.size()<3145728){"画面过大"}
   val r=store.call(J().put("op","recognize").put("kind",if(isCover)"cover" else "copyright").put("base64",Base64.encodeToString(out.toByteArray(),Base64.NO_WRAP)))
   val book=fresh()
   if(isCover)book.put("coverKey",store.encode(image)).put("source","拍照")
   for(k in names.keys.take(7))if(r.s(k).isNotBlank())book.put(k,r.s(k))
   require(book.s("title").isNotBlank()||isbn(book.s("isbn"))!=null){"未识别到书目信息"}
   runOnUiThread{if(!isDestroyed){if(r.s("warning").isNotBlank())toast(r.s("warning"));edit(book,true)}}
  }
 }.create()
 dialog.setOnDismissListener{if(!isDestroyed&&hasWindowFocus())scanner?.start()else root.postDelayed({if(!isDestroyed&&hasWindowFocus())scanner?.start()},300)}
 dialog.show()
}
