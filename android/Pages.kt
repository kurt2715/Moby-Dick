package local.mobydick.app
import android.app.*
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.content.*
import android.net.*
import android.widget.*
import android.view.*
import android.util.Base64
import java.net.URL
import java.time.LocalDate
import java.io.ByteArrayOutputStream

val names=mapOf("title" to "书名","author" to "作者","country" to "国家","translator" to "译者","publisher" to "出版社","published" to "出版日期","isbn" to "ISBN","volumes" to "每套册数","included" to "附带书","category" to "分类","tags" to "标签","description" to "说明","douban" to "豆瓣链接","url" to "图片 URL")
private fun tradeField(kind:String)=when(kind){
 "买入","卖出"->"platform"
 "受赠","赠出","送人"->"party"
 else->null
}

private fun Shelf.stockBadge(book:J):View{
 val count=book.stock()
 val volumes=book.optInt("volumes",1)
 val sets=volumes>1 && count>0 && count%volumes==0
 val number=if(sets)count/volumes else count
 val unit=if(sets)"套" else if(volumes>1)"册" else "本"
 val former=count==0 && book.trades().rows().any{it.s("kind") in listOf("买入","受赠") && it.optInt("count")>0}
 val note=when{
  sets->"共 $count 册"
  former->"曾经拥有"
  count<0->"请核对记录"
  else->""
 }
 val deep=android.graphics.Color.parseColor(if(count>0)"#055254" else "#87420F")
 val pale=android.graphics.Color.parseColor(if(count>0)"#96F2DB" else "#FFD48F")
 val textInk=if(dark)deep else android.graphics.Color.WHITE
 fun textPart(value:String,size:Int)=label(value,size,true).apply{
  setTextColor(textInk)
  setPadding(0,0,0,0)
  includeFontPadding=false
  isSingleLine=true
 }
 return box(true).apply{
  background=round(if(dark)pale else deep).apply{cornerRadius=dp(13).toFloat()}
  setPadding(dp(12),dp(7),dp(12),dp(7))
  contentDescription="现存 $number $unit $note"
  importantForAccessibility=View.IMPORTANT_FOR_ACCESSIBILITY_YES
  add(object:View(this@stockBadge){
   private val paint=android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply{
    color=if(dark)deep else pale
   }
   override fun onDraw(canvas:android.graphics.Canvas){
    canvas.scale(width/22f,height/22f)
    canvas.drawRoundRect(1f,4f,6f,20f,1f,1f,paint)
    canvas.drawRoundRect(7.5f,1f,12f,20f,1f,1f,paint)
    canvas.rotate(-12f,19f,20f)
    canvas.drawRoundRect(16.5f,5f,21f,20f,1f,1f,paint)
   }
  },20,20)
  add(Space(this@stockBadge),8,1)
  add(box().apply{
   gravity=Gravity.CENTER_HORIZONTAL
   add(box(true).apply{
    add(textPart("现存",13),-2)
    add(Space(this@stockBadge),5,1)
    add(textPart(number.toString(),if(number>999)20 else 26),-2)
    add(Space(this@stockBadge),5,1)
    add(textPart(unit,13),-2)
   },-2)
   if(note.isNotEmpty())add(textPart(note,12),-2)
  },-2)
 }
}

fun Shelf.detail(j:J){
 nested=true
 val panel=startPage()
 val status=j.s("status")
 panel.add(box(true).apply{
  isBaselineAligned=false
  setPadding(0,dp(6),0,dp(12))
  add(button("‹ 返回"){home()},-2)
  add(Space(this@detail),0,1,1f)
  if(status=="pending")add(button("加入想买"){moveToWish(j)},-2)
  add(button("编辑",true){edit(j)}.apply{minimumWidth=dp(68);minimumHeight=dp(46)},-2)
 })
 panel.add(scroll(box().apply{
  add(box(true).apply{
   isBaselineAligned=false
   gravity=Gravity.CENTER_VERTICAL
   setPadding(0,dp(6),0,dp(16))
  add(label(j.s("title").ifBlank{"书名待补全"},21,true).apply{setPadding(0,0,dp(8),0)},0,-2,1f)
   if(status=="library")add(stockBadge(j),-2)
  })
  add(box(true).apply{
   add(FrameLayout(this@detail).apply{
    addView(cover(j,140),-1,-1)
    if(status=="library"&&j.s("state") in listOf("未读","在读","已读"))addView(ReadingSeal(this@detail,j.s("state")),FrameLayout.LayoutParams(dp(76),dp(76),Gravity.TOP or Gravity.END))
   },if(resources.configuration.screenWidthDp<360)102 else 124,188)
   add(Space(this@detail),16,1)
   add(box().apply{
    val caption=label("",13)
    val labelWidth=kotlin.math.ceil(caption.paint.measureText("出版日期:")).toInt()
    for(k in names.keys.drop(1).take(6))add(box(true).apply{
     gravity=Gravity.TOP
     addView(label(names[k]+":",13).apply{
      gravity=Gravity.END
      alpha=0.67f
      setPadding(0,dp(4),0,dp(4))
     },LinearLayout.LayoutParams(labelWidth+dp(2),-2))
     add(label(j.s(k).ifBlank{"待核对"},13).apply{
      setPadding(dp(7),dp(4),0,dp(4))
      setTextIsSelectable(true)
     },0,-2,1f)
    })
    doubanSubject(j.s("douban"))?.let{url->
     add(box(true).apply{
      addView(Space(this@detail),LinearLayout.LayoutParams(labelWidth+dp(9),1))
      add(FrameLayout(this@detail).apply{
       contentDescription="在豆瓣读书打开"+j.s("title")
       val mark=ImageView(this@detail).apply{
        setImageBitmap(doubanMark)
        setColorFilter(Color.parseColor(if(dark)"#76DCC1" else "#13765C"))
        scaleType=ImageView.ScaleType.FIT_CENTER
       }
       addView(mark,FrameLayout.LayoutParams(dp(82),dp(16),Gravity.START or Gravity.CENTER_VERTICAL))
       setOnClickListener{browser(url)}
      },100,48)
     })
    }
   },0,-2,1f)
  })
  if(j.optInt("volumes")>1)add(label("每套 "+j.s("volumes")+" 册"))
  for(k in listOf("included","tags","description"))if(j.s(k).isNotBlank())add(label(names[k]+"　"+j.s(k)))
  if(status=="library"){
   add(label("流转记录",16,true))
   fun record(date:String,kind:String,count:String,source:String,header:Boolean=false){
    add(box(true).apply{
     if(header)background=round(card)
     add(label(date,13,header).apply{fontFeatureSettings="tnum"},94)
     add(label(kind,13,header),46)
     add(label(count,13,header),0,-2,1f)
     add(label(source,13,header),0,-2,1.35f)
    })
   }
   record("日期","类型","数量","平台 / 对方",true)
   j.trades().rows().asReversed().forEach{r->
    record(r.s("date").ifBlank{"—"},r.s("kind"),j.unit(r.optInt("count")),
     tradeField(r.s("kind"))?.let{r.s(it)}.orEmpty())
   }
   if(j.trades().length()==0)add(label("暂无流转记录",14))

  }
  if(status in listOf("wish","pending"))add(button("确认入库",true){warn("确认买入","新增 "+j.unit(j.optInt("volumes",1))){accept(listOf(j))}})
  if(status=="pending")add(button("移除暂存"){remove(j)})
  if(status=="trash")add(button("恢复"){
   val original=listOf(j.s("former"),j.s("previous")).firstOrNull{it in listOf("library","wish","pending")}?:"library"
   val copy=J(j.toString()).put("status",original)
   copy.remove("previous");copy.remove("former")
   write(j,copy)
  })
 }),-1,0,1f)
}
fun Shelf.write(before:J?,j:J)=bg{store.save(j,before?.toString());runOnUiThread{home();sync()}}
fun Shelf.moveToWish(old:J){
 if(old.s("status")!="pending")return
 bg{
  store.save(J(old.toString()).put("status","wish"),old.toString())
  runOnUiThread{toast("已加入想买");home();sync()}
 }
}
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
fun Shelf.remove(j:J){
 warn("移至回收站","保留历史记录，可恢复"){
  val copy=J(j.toString()).put("former",j.s("status")).put("status","trash")
  copy.remove("previous")
  write(j,copy)
 }
}
fun Shelf.edit(old:J,new:Boolean=false){
 val j=J(old.toString())
 if(editorOverlay!=null)return
 val layout=box()
 // Share the activity surface instead of allocating a new full-screen window per edit.
 val dialog=object{
  val isShowing get()=editorOverlay===layout && !isDestroyed
  fun dismiss(){if(isShowing)closeEditor()}
 }
 val v=box()
 val fields=mutableMapOf<String,EditText>()
 val photo=FrameLayout(this)
 var photoRev=0
 fun refresh(){photo.removeAllViews();photo.addView(cover(j,110),-1,-1)}
 fun collect(){for((k,f)in fields)j.put(k,f.text.toString().trim())}
 val states=listOf("未读","在读","已读")
 val previousState=j.s("state").ifBlank{"未读"}
 val read=RadioGroup(this).apply{
  orientation=LinearLayout.HORIZONTAL
  for(state in states){
   val option=RadioButton(this@edit).apply{id=View.generateViewId();text=state}
   addView(option,RadioGroup.LayoutParams(0,-2,1f))
   if(previousState==state)check(option.id)
  }
 }
 val trs=box()
 val lines=mutableListOf<()->J>()
 fun checkStock(records:List<J>,allowExisting:Boolean=false):Long{
  val total=records.sumOf{it.optLong("count")*(if(it.s("kind") in listOf("买入","受赠"))1L else -1L)}
  require(total>=0||allowExisting&&total==old.stock().toLong()){"现存数量不能为负数，请先核对转出记录"}
  require(total<=Int.MAX_VALUE){"现存数量超出范围"}
  return total
 }
 fun addTrade(t:J){
  val date=field("年-月-日",t.s("date")).apply{textSize=14f}
  val amt=field("数量",t.s("count")).apply{inputType=android.text.InputType.TYPE_CLASS_NUMBER}
  val from=field("平台",t.s("platform"))
  val who=field("交易对方",t.s("party"))
  val original=t.s("kind").replace("送人","赠出")
  val kinds=listOf("买入","受赠","赠出","卖出","遗失","丢弃")
  var selectedKind=original.ifBlank{"买入"}
  val kind=label("",13,true).apply{gravity=Gravity.CENTER;setTextColor(accent);setPadding(0,0,0,0)}
  fun switchFields(){
   kind.text="$selectedKind ▾"
   val key=tradeField(selectedKind)
   from.visibility=if(key=="platform")View.VISIBLE else View.GONE
   who.visibility=if(key=="party")View.VISIBLE else View.GONE
  }
  switchFields()
  kind.setOnClickListener{
   PopupMenu(this,kind).apply{
    kinds.forEach{menu.add(it)}
    setOnMenuItemClickListener{selectedKind=it.title.toString();switchFields();true}
    show()
   }
  }
  for(f in listOf(date,amt,from,who)){
   f.textSize=13f
   f.setPadding(dp(3),0,dp(3),0)
  }
  amt.gravity=Gravity.CENTER
  val row=box()
  val line:()->J={
   val n=amt.text.toString().toIntOrNull()?:0
   require(n in 1..999999){"数量须为正整数"}
   val day=date.text.toString().trim()
   if(day.isNotBlank()&&day!=t.s("date"))require(runCatching{LocalDate.parse(day)}.isSuccess){"日期请使用年-月-日，例如 2025-05-01"}
   val volumes=fields["volumes"]?.text.toString().toIntOrNull()?.takeIf{it>0}?:1
   require(n==t.optInt("count")||n%volumes==0){"请填写整套册数"}
   val selected=selectedKind
   val updated=J(t.toString()).put("kind",selected).put("count",n).put("date",day)
   // Keep hidden historical data on untouched rows. Clear obsolete fields on type changes.
   if(selected!=original){updated.remove("platform");updated.remove("party")}
   when(tradeField(selected)){
    "platform"->updated.put("platform",from.text.toString().trim())
    "party"->updated.put("party",who.text.toString().trim())
   }
   updated
  }
  lines.add(line)
  row.add(box(true).apply{
   isBaselineAligned=false
   gravity=Gravity.CENTER_VERTICAL
   add(date,92,48);add(kind,54,48);add(amt,42,48)
   add(FrameLayout(this@edit).apply{addView(from,-1,-1);addView(who,-1,-1)},0,48,1f)
   add(ImageButton(this@edit).apply{
    setImageResource(android.R.drawable.ic_menu_delete)
    setColorFilter(accent)
    contentDescription="删除流转记录"
    background=null
    setOnClickListener{
    try{
     val after=checkStock(lines.filterNot{it===line}.map{it()})
     warn("删除这条流转记录？","${date.text}  $selectedKind  ${amt.text} 册\n删除后现存 $after 册，确认保存后生效。"){
      lines.remove(line)
      trs.removeView(row)
     }
    }catch(e:Exception){toast(e.message?:"请核对剩余记录")}
    }
   },44,48)
  })
  row.setPadding(0,0,0,dp(10))
  trs.add(row)
 }
 val status=label("输入 ISBN 或豆瓣图书链接，获取书目与封面。",13)
 var fetching=false
 var saving=false
 var fetchedPair:Pair<String,String>?=null
 fun showStatus(msg:String,failed:Boolean=false){
  status.text=msg
  status.setTextColor(if(!failed)accent else android.graphics.Color.parseColor(if(dark)"#FFAB96" else "#A1311B"))
 }
 fun commit(){
  if(fetching)return toast("正在获取资料，请稍候")
  if(saving)return
  try{
   collect()
   val n=j.s("volumes").ifBlank{"1"}.toIntOrNull()
   require(n!=null&&n in 1..9999){"每套册数须为 1 到 9999"}
   val chosen=read.findViewById<RadioButton>(read.checkedRadioButtonId)?.text?.toString()
   j.put("volumes",n).put("state",chosen?:previousState)
   val code=j.s("isbn")
   if(code.isNotEmpty()&&(new||code!=old.s("isbn")))j.put("isbn",isbn(code)?:error("ISBN 无效"))
   require(j.s("title").isNotBlank()||code.isNotEmpty()){"请输入书名或 ISBN，或先用豆瓣链接获取信息"}
   if(j.s("status")=="library"){
    val records=lines.map{it()}
    checkStock(records,records.size==old.trades().length())
    j.put("trades",A(records))
   }
   if(j.stock()>old.stock())j.put("entered",System.currentTimeMillis()).remove("entryEstimated")
   val pair=j.s("isbn") to j.s("douban")
   if(fetchedPair==pair)j.remove("lookup")
   else if(new||pair!=(old.s("isbn") to old.s("douban"))){
    if(pair.first.isNotBlank()||pair.second.isNotBlank())j.put("lookup",true) else j.remove("lookup")
   }
   val saved=J(j.toString())
   saving=true
   bg{
    try{
     if(saved.s("isbn").isNotEmpty()&&(new||saved.s("isbn")!=old.s("isbn")))require(match(saved.s("isbn"))==null){"ISBN 已在库，请编辑原记录"}
     store.save(saved,if(new)null else old.toString())
     runOnUiThread{
      if(dialog.isShowing){dialog.dismiss();detail(saved)}
      toast(if(googleReady())"已保存到本机，等待同步" else "已保存到本机，登录后可同步")
      sync()
     }
    }catch(e:Exception){runOnUiThread{saving=false;toast(e.message?:"保存失败，请重试")}}
   }
  }catch(e:Exception){toast(e.message?:"检查输入")}
 }
 layout.add(box(true).apply{
  isBaselineAligned=false
  setPadding(0,dp(6),0,dp(10))
  add(button("取消"){if(!saving)dialog.dismiss()},-2)
  add(Space(this@edit),0,1,1f)
  add(button("确认保存",true){commit()},-2)
 })
 layout.add(scroll(v),-1,0,1f)
 v.setPadding(dp(8),0,dp(8),dp(24))
 v.add(label(if(new)"新增图书" else "编辑图书",21,true).apply{setPadding(dp(5),dp(6),0,dp(12))})
 refresh()
 fun getPhoto(mode:String,data:Uri?=null,onlyCover:Boolean=false){
  if(saving)return
  collect()
  val source=J(j.toString())
  val copy=J(j.toString())
  val rev=++photoRev
  fetching=true
  showStatus(if(mode=="豆瓣"&&!onlyCover)"正在获取书目和封面…" else "正在读取封面…")
  bg(true){
   try{
    if(mode=="豆瓣"){
     val raw=copy.s("isbn")
     val url=copy.s("douban")
     require(raw.isNotBlank()||url.isNotBlank()){"请填写 ISBN 或豆瓣图书链接"}
     if(raw.isNotBlank())copy.put("isbn",isbn(raw)?:error("ISBN 校验失败，请检查数字"))
     if(url.isNotBlank()){
      val id=Regex("""https?://book[.]douban[.]com/subject/([0-9]{1,15})/?(?:[?#].*)?""").matchEntire(url)?.groupValues?.get(1)
      require(id!=null){"请使用 book.douban.com/subject/数字/ 格式的图书链接"}
      copy.put("douban","https://book.douban.com/subject/$id/")
     }
     check(googleReady()){"请先在设置登录 Google。离线时可手动填写书名保存"}
     lookup(copy,true)
    }else{
     val stream=if(data!=null)contentResolver.openInputStream(data)?:error("无法读取图片") else{
      require(copy.s("url").startsWith("https://")){"请填写 HTTPS 图片地址"}
      URL(copy.s("url")).openConnection().apply{connectTimeout=8000;readTimeout=9000}.getInputStream()
     }
     val bytes=ByteArrayOutputStream()
     stream.use{val buf=ByteArray(8192);while(true){val n=it.read(buf);if(n<0)break;bytes.write(buf,0,n);require(bytes.size()<12000000){"图片不能超过 12 MB"}}}
     copy.put("coverKey",store.fromBytes(bytes.toByteArray()))
    }
    runOnUiThread{
     if(!dialog.isShowing||rev!=photoRev)return@runOnUiThread
     fetching=false
     val keys=if(mode=="豆瓣")listOf("isbn","douban") else if(mode=="网址")listOf("url") else emptyList()
     if(keys.any{fields.getValue(it).text.toString().trim()!=source.s(it)}){
      showStatus("输入已更改，请重新获取",true)
      return@runOnUiThread
     }
     if(mode=="豆瓣"&&!onlyCover){
      for((k,f)in fields)if((f.text.isBlank()||k in keys)&&copy.s(k).isNotEmpty())f.setText(copy.s(k))
      fetchedPair=copy.s("isbn") to copy.s("douban")
     }
     if(copy.s("coverKey")!=source.s("coverKey")){
      j.put("coverKey",copy.s("coverKey")).put("source",mode);refresh()
      showStatus(if(mode=="豆瓣"&&!onlyCover)"已补全空白字段并预览封面，核对后确认保存。" else "封面已预览，确认保存后生效。")
     }else showStatus("书目已查询，未获取到封面。可上传图片或使用图片 URL。",true)
    }
   }catch(e:Exception){
    val reason=when(e){
     is java.net.SocketTimeoutException->"连接超时，请稍后重试"
     is java.net.UnknownHostException,is java.net.ConnectException->"请检查网络，联网后重试"
     else->e.message?.take(120)?:"请检查输入或图片格式"
    }
    runOnUiThread{
     if(dialog.isShowing&&rev==photoRev){fetching=false;showStatus("获取失败 · $reason",true)}
    }
   }
  }
 }
 fun fieldRow(k:String){
  val name=names.getValue(k)
  val f=field(name,j.s(k));fields[k]=f
  if(k=="description"){f.isSingleLine=false;f.minLines=3}
  v.add(box(true).apply{add(label(name,13),76);add(f,0,-2,1f)})
 }
 fieldRow("isbn");fieldRow("douban")
 v.add(box(true).apply{
  add(photo,96,136)
  add(box().apply{
   add(button("获取书目和封面",true){getPhoto("豆瓣")})
   add(button("仅获取封面"){getPhoto("豆瓣",onlyCover=true)})
   add(button("上传封面"){
    result={getPhoto("上传",it)}
    runCatching{startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).setType("image/*"),2)}.onFailure{result=null;showStatus("无法打开图片选择器",true)}
   })
   add(button("从图片 URL 获取"){getPhoto("网址")})
  },0,-2,1f)
 })
 fieldRow("url")
 v.add(status)
 for(k in names.keys)if(k !in fields)fieldRow(k)
 v.add(button("Gemini 建议分类、标签与说明"){
  collect();val arg=J().put("op","ai").put("task","enrich").put("query","为这本书推荐分类、标签和简介").put("books",A().put(publicBook(j)))
  bg(true){val r=store.call(arg).getJSONObject("suggestion")
   runOnUiThread{if(dialog.isShowing)warn("确认建议",r.toString(2)){for(k in listOf("category","tags","description"))if(r.s(k).isNotBlank())fields[k]?.setText(r.s(k))}}
  }
 })
 v.add(label("阅读状态"))
 if(previousState !in states)v.add(label("原状态为“$previousState”，不选择新状态时保留。",13))
 v.add(read)
 if(j.s("status")=="library"){
 v.add(label("流转记录 · 数量按册填写",16,true))
 v.add(box(true).apply{
  background=round(card)
  add(label("日期",12,true),92)
  add(label("类型",12,true).apply{gravity=Gravity.CENTER},54)
  add(label("册数",12,true).apply{gravity=Gravity.CENTER},42)
  add(label("平台 / 对方",12,true),0,-2,1f)
 })
 v.add(trs)
 if(new)addTrade(trade()) else j.trades().rows().forEach{addTrade(it)}
 v.add(button("＋ 新增记录"){addTrade(trade(fields["volumes"]!!.text.toString().toIntOrNull()?:1))})
 }
 if(!new&&j.s("status")!="trash")v.add(button("移至回收站"){dialog.dismiss();remove(old)})
 root.visibility=View.GONE
 editorOverlay=layout
 layout.setBackgroundColor(if(dark)0xFF13222D.toInt() else 0xFFFCFCFA.toInt())
 layout.setOnApplyWindowInsetsListener{view,i->
  val keyboard=if(android.os.Build.VERSION.SDK_INT>=30)i.getInsets(WindowInsets.Type.ime()).bottom else 0
  view.setPadding(dp(8),i.systemWindowInsetTop,dp(8),maxOf(keyboard,i.systemWindowInsetBottom))
  i
 }
 addContentView(layout,ViewGroup.LayoutParams(-1,-1))
 layout.requestApplyInsets()
}
fun Shelf.match(code:String):J? {
 if(store.indexed){
  val sql="select body from books join catalog_v1 using(id) where status!='trash' and isbn=? limit 1"
  store.query(sql,code).firstOrNull()?.let{return J(it)}
  // Older imports may retain ISBN-10 or hyphenated identifiers.
  return store.query("select body from books join catalog_v1 using(id) where status!='trash' and length(isbn)>0 and length(isbn)!=13")
    .asSequence().map{J(it)}.firstOrNull{isbn(it.s("isbn"))==code}
 }
 return store.query("select body from books where body like ?", "%$code%").asSequence().map{J(it)}.firstOrNull{it.s("status")!="trash"&&isbn(it.s("isbn"))==code}
}
fun Shelf.scan(panel:LinearLayout){
 val hint=label("将 ISBN 条码或二维码置于画面内",14)
 val input=field("手动输入 ISBN")
 var last=""
 var stored=0
 var pending=false
 var finishing=false
 val seen=mutableSetOf<String>()
 fun stage(raw:String){
  val code=isbn(raw)?:return toast("ISBN 校验失败")
  if(code==last)return
  last=code
  hint.text="已识别 $code · 正在核对"
  bg{
   try{
   val existing=match(code)
   if(existing!=null){
    runOnUiThread{
     seen.add(code)
     val status=existing.s("status")
     if(status=="pending")pending=true
     val location=when(status){"pending"->"已在待确认";"wish"->"已在想买";else->"已在藏书"}
     hint.text="$location · "+existing.s("title").ifBlank{code}+"，点击查看"
     hint.setOnClickListener{
       if(existing.s("status")=="library")AlertDialog.Builder(this).setTitle(existing.s("title")).setMessage("当前"+existing.unit()+"。是否增加副本？").setNeutralButton("查看"){_,_->detail(existing)}.setPositiveButton("确认增加"){_,_->accept(listOf(existing))}.setNegativeButton("跳过",null).show()
       else detail(existing)
      }
    }
   }else{
    store.save(fresh().put("isbn",code).put("lookup",true))
    runOnUiThread{stored++;seen.add(code);panel.performHapticFeedback(1);hint.setOnClickListener(null);hint.text="$code · 已暂存 $stored 本";sync()}
   }
   }catch(e:Exception){runOnUiThread{last="";hint.text="暂存失败，请重试 · "+e.message}}
  }
 }
 scanner=Scanner(this,{hint.text=it},{stage(it)}).apply{
  if(checkSelfPermission("android.permission.CAMERA")!=0)visibility=View.GONE
 }
 val preview=FrameLayout(this).apply{
  background=round(android.graphics.Color.BLACK)
  clipToOutline=true
  addView(scanner!!,-1,-1)
  addView(ScanGuide(this@scan),-1,-1)
 }
 panel.add(preview,-1,0,1f)
 val controls=box().apply{setPadding(0,dp(6),0,dp(14))}
 controls.add(hint.apply{
  gravity=Gravity.CENTER
  maxLines=2
  minimumHeight=dp(52)
  setTextColor(accent)
  ellipsize=android.text.TextUtils.TruncateAt.END
 })
 fun submit(){
  val raw=input.text.toString()
  if(isbn(raw)==null)return toast("请检查 ISBN")
  last=""
  stage(raw)
  input.text.clear()
  input.clearFocus()
  getSystemService(android.view.inputmethod.InputMethodManager::class.java)?.hideSoftInputFromWindow(input.windowToken,0)
 }
 controls.add(box(true).apply{
  background=round(card)
  setPadding(dp(10),dp(4),dp(4),dp(4))
  add(input.apply{
   imeOptions=android.view.inputmethod.EditorInfo.IME_ACTION_DONE
   setOnEditorActionListener{_,_,event->
    if(event==null || event.action==KeyEvent.ACTION_UP)submit()
    true
   }
   background=null
  },0,50,1f)
  add(button("暂存",true){submit()},78,48)
 })
 controls.add(Space(this),1,12)
 controls.add(box(true).apply{
  add(button("拍照识别"){captureBook()}.apply{background=round(card)},0,52,1f)
  add(Space(this@scan),12,1)
  add(button("补光灯"){scanner?.flash()}.apply{background=round(card)},0,52,1f)
 })
 controls.add(Space(this),1,12)
 controls.add(button("结束扫描",true){
   val active=scanner
   if(!finishing && active!=null){
    finishing=true
    active.finish{
     // stage() uses the serial database worker. Wait for its UI acknowledgements.
     bg{runOnUiThread{
      if(scanner!==active||isDestroyed)return@runOnUiThread
      if(stored>0||pending){
       toast("新增暂存 $stored 本 · 已有 ${seen.size-stored} 本")
       q="";offset=0;filter="全部";page="待确认";home()
      }else{
       finishing=false
       last=""
       if(seen.isEmpty()&&!hint.text.startsWith("暂存失败")){
        hint.text="未识别有效 ISBN，请对准书背 978 或 979 开头的条形码，或手动输入"
        toast("没有新增记录，请重新扫描")
       }else if(seen.isNotEmpty())toast("已识别 ${seen.size} 本，均已有记录，未重复暂存")
       if(hasWindowFocus())active.start()
      }
     }}
    }
   }
  },-1,54)
 panel.add(scroll(controls))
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

// Convert the wordmark's pale matte to a template, including antialiased edges.
private val Shelf.doubanMark: Bitmap
 get() {
  val src=BitmapFactory.decodeResource(resources,resources.getIdentifier("douban","drawable",packageName))
  val mask=Bitmap.createBitmap(src.width,src.height,Bitmap.Config.ARGB_8888)
  for(y in 0 until src.height)for(x in 0 until src.width){
   val c=src.getPixel(x,y)
   val distance=maxOf(237-Color.red(c),244-Color.green(c),237-Color.blue(c))
   mask.setPixel(x,y,Color.argb((distance.coerceIn(0,110)*Color.alpha(c))/110,255,255,255))
  }
  return mask
 }
