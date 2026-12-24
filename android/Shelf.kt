@file:Suppress("DEPRECATION")
package local.mobydick.app

import android.app.*
import android.content.*
import android.content.res.Configuration
import android.graphics.*
import android.graphics.drawable.GradientDrawable
import android.os.*
import android.view.*
import android.widget.*
import android.text.*
import android.util.Base64
import android.net.*
import java.util.concurrent.*
import java.util.concurrent.atomic.AtomicBoolean
import java.util.Locale

class Shelf:Activity(){
 val imageNetwork=Executors.newFixedThreadPool(2)
 val searchWorker=Executors.newSingleThreadExecutor()
 val cloud=Executors.newSingleThreadExecutor()
 val store by lazy{Store(applicationContext)}
 private val worker=Executors.newSingleThreadExecutor()
 val pool=Executors.newFixedThreadPool(2)
 val periodicSync=object:Runnable{
  override fun run(){if(!isDestroyed&&!isFinishing){if(googleReady()&&!busy.get())sync();root.postDelayed(this,90000L)}}
 }
 val busy=AtomicBoolean()
 val resync=AtomicBoolean()
 val cache=object:android.util.LruCache<String,Bitmap>(12*1024*1024){override fun sizeOf(k:String,b:Bitmap)=b.byteCount}
 var page="藏书"
  set(value){if(value!=field)smart=null;field=value}
 var filter="全部"
 var q=""
  set(value){smart=null;field=value}
 var list=false;var asc=false;var offset=0
 private var smart:SmartResult?=null
 var scanner:Scanner?=null
 var result:((Uri)->Unit)?=null
 @Volatile var gen=0
 lateinit var root:LinearLayout
 val dark get()=resources.configuration.uiMode and 48==32
 val ink get()=Color.parseColor(if(dark)"#e2eef6" else "#163348")
 val accent get()=Color.parseColor(if(dark)"#90d8df" else "#116781")
 val card get()=Color.parseColor(if(dark)"#233947" else "#ecf3f5")
 fun dp(n:Int)=(resources.displayMetrics.density*n).toInt()
 fun round(c:Int)=GradientDrawable().apply{setColor(c);cornerRadius=dp(10).toFloat()}
 fun box(row:Boolean=false)=LinearLayout(this).apply{orientation=if(row)0 else 1;if(row){isBaselineAligned=false;gravity=Gravity.CENTER_VERTICAL}}
 fun LinearLayout.add(v:View,w:Int=-1,h:Int=-2,weight:Float=0f){addView(v,LinearLayout.LayoutParams(if(w>0)dp(w)else w,if(h>0)dp(h)else h,weight))}
 fun label(s:String,z:Int=15,b:Boolean=false)=TextView(this).apply{text=s;textSize=z.toFloat();setTextColor(ink);if(b)setTypeface(null,1);setPadding(dp(5),dp(5),dp(5),dp(5))}
 fun button(s:String,active:Boolean=false,f:()->Unit)=label(s,14,true).apply{gravity=17;setPadding(dp(9),dp(11),dp(9),dp(11));setTextColor(if(active)Color.WHITE else accent);if(active)background=round(Color.rgb(19,92,117));setOnClickListener{f()}}
 fun field(h:String,v:String="")=EditText(this).apply{hint=h;setText(v);textSize=15f;setTextColor(ink);isSingleLine=true}
 fun toast(s:String)=runOnUiThread{Toast.makeText(this,s.take(120),Toast.LENGTH_SHORT).show()}
 fun warn(t:String,m:String,f:()->Unit){AlertDialog.Builder(this).setTitle(t).setMessage(m).setPositiveButton("确认"){_,_->f()}.setNegativeButton("取消",null).show()}
 fun bg(net:Boolean=false,f:()->Unit){if(isDestroyed)return;(if(net)cloud else worker).execute{try{f()}catch(e:Exception){toast(e.message?:"操作失败")}}}
 fun scroll(v:View)=ScrollView(this).apply{addView(v)}
 private data class CatalogKey(val page:String,val term:String,val filter:String,val asc:Boolean,val list:Boolean,val offset:Int,val smart:Boolean)
 private data class Anchor(val id:String,val index:Int,val y:Int)
 private val anchors=android.util.LruCache<CatalogKey,Anchor>(16)
 private var bookmark:(()->Unit)?=null
 private val brand by lazy{resources.getIdentifier("whale","mipmap",packageName)}
 private var tabsFor=""
 private var tabs:LinearLayout?=null
 private var rebuilds=0
 private var lastReclaim=0L
 private val trimWorkingSet=Runnable{
  if(!isDestroyed && editorOverlay==null && scanner==null){
   cache.evictAll()
   val now=SystemClock.elapsedRealtime()
   val compact=rebuilds>=25 && now-lastReclaim>60000
   if(compact){rebuilds=0;lastReclaim=now}
   worker.execute{
    android.database.sqlite.SQLiteDatabase.releaseMemory()
    releaseTransliterators()
    // Reclaim detached text controls and their native peers after long editing sessions.
    if(compact)Runtime.getRuntime().gc()
   }
  }
 }
 override fun onUserInteraction(){
  super.onUserInteraction()
  if(::root.isInitialized){
   root.removeCallbacks(trimWorkingSet)
   root.postDelayed(trimWorkingSet,3000)
  }
 }
 fun startPage():LinearLayout{
  rebuilds++
  root.removeCallbacks(trimWorkingSet)
  root.postDelayed(trimWorkingSet,3000)
  bookmark?.invoke()
  bookmark=null
  countsLabel=null;syncLabel=null;refreshCatalog=null;scanner?.dispose();scanner=null;gen++;root.removeAllViews()
  val content=box();root.add(content,-1,0,1f)
  root.setBackgroundColor(Color.parseColor(if(dark)"#13222d" else "#fcfcfa"))
  if(tabsFor!=page || tabs==null){tabsFor=page;tabs=bottomTabs()}
  root.add(tabs!!)
  return content
 }
 val callback=object:ConnectivityManager.NetworkCallback(){override fun onAvailable(n:Network){runOnUiThread{sync()}}}
 override fun onCreate(state:Bundle?){
  super.onCreate(state);actionBar?.hide()
  if(Build.VERSION.SDK_INT>=30){
   window.setDecorFitsSystemWindows(false)
   window.insetsController?.setSystemBarsAppearance(if(dark)0 else 24,24)
  }else if(!dark)window.decorView.systemUiVisibility=View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR or View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR
  window.setBackgroundDrawable(null)
  root=box();root.setBackgroundColor(Color.parseColor(if(dark)"#13222d" else "#fcfcfa"))
  root.setOnApplyWindowInsetsListener{v,i->v.setPadding(dp(11),i.systemWindowInsetTop,dp(11),i.systemWindowInsetBottom+dp(4));i}
  setContentView(root)
  home()
  getSystemService(ConnectivityManager::class.java).registerDefaultNetworkCallback(callback)
 }
 override fun onResume(){super.onResume();scanner?.start();sync();root.removeCallbacks(periodicSync);root.postDelayed(periodicSync,90000L)}
 override fun onPause(){root.removeCallbacks(periodicSync);scanner?.stop();super.onPause()}
 override fun onDestroy(){root.removeCallbacks(trimWorkingSet);scanner?.dispose();getSystemService(ConnectivityManager::class.java).unregisterNetworkCallback(callback);worker.shutdown();pool.shutdown();cloud.shutdown();searchWorker.shutdownNow();imageNetwork.shutdownNow();super.onDestroy()}
 var countsLabel:TextView?=null
 var syncLabel:TextView?=null
 var syncMessage=""
 var refreshCatalog:(()->Unit)?=null
 var nested=false
 var editorOverlay:LinearLayout?=null
 fun closeEditor(){
  val view=editorOverlay?:return
  getSystemService(android.view.inputmethod.InputMethodManager::class.java)?.hideSoftInputFromWindow(view.windowToken,0)
  editorOverlay=null
  (view.parent as? ViewGroup)?.removeView(view)
  root.visibility=View.VISIBLE
 }
 override fun onBackPressed(){if(editorOverlay!=null){closeEditor();return};if(nested||page!="藏书"){if(!nested)page="藏书";home()}else super.onBackPressed()}
 override fun onActivityResult(r:Int,c:Int,d:Intent?){super.onActivityResult(r,c,d);if(r==GOOGLE_PICK){onAccount(c,d);return};if(c==-1)d?.data?.let{result?.invoke(it)};result=null}
 override fun onRequestPermissionsResult(r:Int,p:Array<out String>,a:IntArray){if(a.firstOrNull()==0)scanner?.apply{visibility=View.VISIBLE;start()}else toast("可使用手动输入")}
 val seenCovers=ConcurrentHashMap.newKeySet<String>()
 fun cover(j:J,w:Int):ImageView{
  val v=ImageView(this);v.scaleType=ImageView.ScaleType.FIT_CENTER
  val sample=if(w<90)4 else 2
  val key=j.s("coverKey")+"-"+when{w<90->"list";w<=100->"grid";else->"detail"}
  val cached=cache.get(key)
  if(cached!=null){v.setImageBitmap(cached);return v}
  v.setImageResource(brand)
  val k=j.s("coverKey")
  if(k.isNotEmpty())pool.execute{
    runCatching{
     val options=BitmapFactory.Options().apply{
      inSampleSize=sample
      if(w<=100)inPreferredConfig=Bitmap.Config.RGB_565
     }
     val b=cache.get(key)?:run{
      val file=store.file(k)
      if(!file.exists()&&googleReady()&&seenCovers.add(k))imageNetwork.execute{
       runCatching{
        val data=store.call(J().put("op","coverGet").put("key",k)).getString("base64")
        store.receive(k,Base64.decode(data,0))
        val thumb=BitmapFactory.decodeFile(file.path,options)
        runOnUiThread{v.setImageBitmap(thumb)}
       }.onFailure{seenCovers.remove(k)}
      }
      if(!file.exists())null else BitmapFactory.decodeFile(file.path,options)?.also{cache.put(key,it)}
     }
     if(b!=null)runOnUiThread{v.setImageBitmap(b)}
    }
  }
  return v
 }
 fun home(){
  nested=false
  val panel=startPage()
  if(page=="设置"){settings(panel);return}
  panel.add(box(true).apply{
   add(ImageView(this@Shelf).apply{setImageResource(brand)},38,38)
   add(label(if(page=="藏书")"白鲸" else page,22,true),0,-2,1f)
   if(page!="扫码")add(button("＋ 新增",true){edit(fresh(if(page=="想买")"wish" else "library"),true)},-2)
  },-1,57)
  if(page=="扫码"){panel.setPadding(0,dp(8),0,0);scan(panel);return}
  val input=field("搜索书名、作者、ISBN 或提问",q)
  input.imeOptions=3
  panel.add(input)
  val bar=box(true);val info=label("",13);bar.add(info,0,-2,1f)
  val grid=GridView(this).apply{isVerticalScrollBarEnabled=false};grid.verticalSpacing=dp(10);grid.horizontalSpacing=dp(9)
  val nav=box(true)
  val modeButton=button(if(list)"封面" else "列表"){}
  modeButton.isSingleLine=true
  val canSwitch=page!="待确认"
  var current=emptyList<J>()
  val note=label("",13).apply{maxLines=2;ellipsize=TextUtils.TruncateAt.END}
  val summary=box(true).apply{
   background=round(card)
   visibility=View.GONE
   add(object:ScrollView(this@Shelf){
    override fun onMeasure(w:Int,h:Int){
     val cap=dp(160)
     val limit=if(MeasureSpec.getMode(h)==MeasureSpec.UNSPECIFIED)cap else minOf(cap,MeasureSpec.getSize(h))
     super.onMeasure(w,MeasureSpec.makeMeasureSpec(limit,MeasureSpec.AT_MOST))
    }
   }.apply{addView(note)},0,-2,1f)
  }
  fun showNote(text:String){
   val area=summary.getChildAt(0)
   area.layoutParams=area.layoutParams.apply{height=-2}
   area.scrollTo(0,0)
   note.ellipsize=TextUtils.TruncateAt.END
   note.text=text
   note.maxLines=2
   summary.visibility=if(text.isBlank())View.GONE else View.VISIBLE
   note.setOnClickListener{
    val expanded=note.maxLines==2
    note.maxLines=if(expanded)Int.MAX_VALUE else 2
    note.ellipsize=if(expanded)null else TextUtils.TruncateAt.END
    area.scrollTo(0,0)
   }
  }
  var pendingSearch=0
  fun load(ai:Boolean=false,force:Boolean=false){
   if(ai&&pendingSearch!=0)return
   if(ai){
    input.clearFocus()
    getSystemService(android.view.inputmethod.InputMethodManager::class.java)?.hideSoftInputFromWindow(input.windowToken,0)
   }
   val result=smart
   showNote(result?.let{it.label+" · "+it.answer.ifBlank{"查询完成"}}?:"")
   val term=q.trim().lowercase()
   val related=if(result==null)referenceTerms(term)else emptyList()
   if(related.isNotEmpty())showNote("本地相关 · 含词典、手册、年鉴等")
   val id=++gen
   val horizontal=list||!canSwitch
   val target=page;val selected=filter;val skip=offset
   val key=CatalogKey(target,term,selected,asc,horizontal,skip,result!=null)
   val order=if(asc)"asc" else "desc"
   bg{
    val status=when(target){"想买"->"wish";"待确认"->"pending";"回收站"->"trash";else->"library"}
    val plan=if(store.indexed)catalogQuery(status,selected,term,result,related) else null
    val simple=plan!=null || selected=="全部"&&!Regex("京东|当当|淘宝|今年|去年|未读|没读|受赠|买|卖出|赠出").containsMatchIn(term)
    val scope="(instr(body,'\"status\":\"$status\"')>0 OR instr(body,'\"status\": \"$status\"')>0)"
    val args=plan?.args ?: when{
     result!=null->(result.ids+result.words).toTypedArray()
     related.isNotEmpty()->related.toTypedArray()
     simple&&term.isNotEmpty()->arrayOf(isbn(term)?:term)
     else->emptyArray<String>()
    }
    val source=if(plan==null)"books" else "books join catalog_v1 using(id)"
    val where=plan?.condition ?: scope+when{
     related.isNotEmpty()->" AND ("+args.joinToString(" OR "){"instr(search,?)>0"}+")"
     result==null->if(args.isEmpty())"" else " AND instr(search,?)>0"
     result.ids.isNotEmpty()->" AND id IN ("+args.joinToString(","){"?"}+")"
     result.words.isNotEmpty()->" AND ("+args.joinToString(" OR "){"instr(search,?)>0"}+")"
     else->" AND 0"
    }
    val rows=mutableListOf<J>()
    var total=0
    val limit=if(simple)"limit 60 offset $skip" else ""
    if(simple){
     val table=if(plan!=null&&"search" !in where)"catalog_v1" else source
     total=store.query("select count(*) from $table where $where",*args).first().toInt()
    }
    store.db.rawQuery("select body,search from $source where $where order by entered $order,id $limit",args).use{c->
     while(c.moveToNext()){
      if(id!=gen)return@bg
      val j=J(c.getString(0))
      if(!simple){
       if(selected!="全部"&&!(when(selected){"现存"->j.stock()>0;"曾经拥有"->j.stock()==0;"多册"->j.optInt("volumes")>1;else->j.s("state")==selected}))continue
       if(result==null&&related.isEmpty()&&term.isNotEmpty()&&term !in c.getString(1)&&!j.hits(term))continue
       if(total++ !in skip until skip+60)continue
      }
      rows.add(j)
     }
    }
    runOnUiThread{
     if(id!=gen||isDestroyed)return@runOnUiThread
     bookmark?.invoke()
     val anchor=anchors.get(key)
     current=rows
     info.text="$total 条 · 第 ${skip/60+1} 页"
     val columns=if(horizontal)1 else if(resources.configuration.screenWidthDp<320)2 else 3
     grid.numColumns=columns
     modeButton.text=if(horizontal)"封面" else "列表"
     grid.adapter=object:BaseAdapter(){
      override fun getCount()=rows.size
      override fun getItem(i:Int)=rows[i]
      override fun getItemId(i:Int)=i.toLong()
      override fun getView(i:Int,v:View?,p:ViewGroup):View{
       val j=rows[i]
       if(v?.tag===j)return v
       val title=j.s("title").ifBlank{"待补全"}
       val publisher=j.s("publisher").ifBlank{"出版社待补全"}
       val author=j.s("author").ifBlank{"作者待补全"}
       val state=j.s("state")
       fun line(text:String,size:Int,bold:Boolean=false,n:Int=1)=label(text,size,bold).apply{
        setLines(n);ellipsize=TextUtils.TruncateAt.END
        val inset=if(horizontal)dp(5) else 0
        setPadding(inset,dp(2),inset,dp(2))
       }
       return box(horizontal).apply{
        tag=j
        setPadding(dp(3),dp(5),dp(3),dp(5))
        if(horizontal){
         background=round(card)
         add(cover(j,68),68,100)
        }else{
         val jacket=FrameLayout(this@Shelf)
         if(target=="想买"){
          jacket.background=round(card)
          jacket.clipToOutline=true
         }
         val image=cover(j,100)
         if(j.s("coverKey").isNotEmpty())image.scaleType=ImageView.ScaleType.FIT_START
         else if(target=="想买")image.setPadding(dp(16),0,dp(16),0)
         jacket.addView(image,FrameLayout.LayoutParams(-1,-1))
         if(target=="藏书"&&state in listOf("未读","在读","已读")){
          jacket.addView(ReadingSeal(this@Shelf,state),FrameLayout.LayoutParams(dp(54),dp(54),Gravity.END or Gravity.TOP))
         }
         add(jacket,-1,((resources.configuration.screenWidthDp-40)/columns*1.44).toInt().coerceIn(110,175))
        }
        add(box().apply{
         add(line(title,if(horizontal)16 else 14,true,if(horizontal)1 else 2))
         add(line(author,13))
         if(horizontal||target=="想买"||target=="待确认"){
          if(target=="想买"||target=="待确认")add(line("译者  "+j.s("translator").ifBlank{"待补全"},12))
          add(line(publisher,13))
         }
         add(line(j.s("isbn"),11))
         if(target=="藏书")add(line("现存 "+j.unit(),12,true).apply{setTextColor(accent)})
         if(target=="待确认")add(line(if(j.optBoolean("lookup"))"待联网补全" else "点击核对并入库",12))
        },if(horizontal)0 else -1,-2,if(horizontal)1f else 0f)
       }
      }
     }
     if(anchor!=null && rows.isNotEmpty()){
      val pos=rows.indexOfFirst{it.id()==anchor.id}.takeIf{it>=0}?:anchor.index.coerceAtMost(rows.lastIndex)
      // GridView can ignore setSelectionFromTop in touch mode. Correct the
      // row and its clipped pixels before displaying the first frame.
      grid.viewTreeObserver.addOnPreDrawListener(object:android.view.ViewTreeObserver.OnPreDrawListener{
       override fun onPreDraw():Boolean{
        grid.viewTreeObserver.removeOnPreDrawListener(this)
        if(id!=gen)return true
        val cols=grid.numColumns.coerceAtLeast(1)
        var previous=Int.MAX_VALUE
        for(step in 0..rows.size){
         val top=grid.getChildAt(0)?:break
         val delta=(pos/cols-grid.firstVisiblePosition/cols)*(top.height+grid.verticalSpacing)+top.top-grid.paddingTop-anchor.y
         if(delta==0||delta==previous)break
         previous=delta
         grid.scrollListBy(delta.coerceIn(-grid.height/2,grid.height/2))
        }
        return true
       }
      })
     }
     bookmark={
      val first=grid.firstVisiblePosition
      val child=grid.getChildAt(0)
      if(first in rows.indices && child!=null){
       anchors.put(key,Anchor(rows[first].id(),first,child.top-grid.paddingTop))
      }
     }
     nav.removeAllViews()
     if(skip>0)nav.add(button("上一页"){offset-=60;load()},0,-2,1f)
     if(total>skip+60)nav.add(button("下一页"){offset+=60;load()},0,-2,1f)
     if(target=="待确认"&&rows.isNotEmpty())nav.add(button("本页全部入库"){warn("确认入库","将本页 ${rows.size} 条记录加入藏书"){accept(rows)}},0,-2,1f)
     if(ai&&term.isNotBlank()&&pendingSearch==0&&(force||listOf("推荐","哪些","关于","帮我","适合","为什么","类似","列出").any{it in term})){
      pendingSearch=id
      showNote("正在智能查询 · 当前显示本地结果")
      ask(term,rows,scope){reply->
       if(pendingSearch!=id || isDestroyed || !panel.isAttachedToWindow)return@ask
       pendingSearch=0
       if(q.trim().lowercase()!=term || page!=target)return@ask
       reply.fold({answer->
        if(answer.ids.isEmpty()&&answer.words.isEmpty())showNote("未获得匹配书目 · 当前显示本地结果")
        else{smart=answer;offset=0;load()}
       },{showNote(searchFailure(it)+" · 当前显示本地结果")})
      }
     }
    }
   }
  }
  bar.add(button("✦ AI"){
   if(q.isBlank())toast("在搜索框中输入问题")
   else{smart=null;offset=0;load(true,true)}
  },-2)
  val orderButton=button(if(asc)"入库 ↑" else "入库 ↓"){}
  orderButton.setOnClickListener{
   asc=!asc
   orderButton.text=if(asc)"入库 ↑" else "入库 ↓"
   offset=0
   load()
  }
  bar.add(orderButton,-2)
  if(canSwitch){
   modeButton.setOnClickListener{list=!list;modeButton.text=if(list)"封面" else "列表";load()}
   bar.add(modeButton,-2)
  }
  panel.add(bar)
  if(page=="藏书"){
   panel.add(HorizontalScrollView(this).apply{
    isHorizontalScrollBarEnabled=false
    setPadding(0,dp(4),0,dp(10))
    addView(box(true).apply{
     for(t in listOf("全部","现存","曾经拥有","多册","未读","在读","已读")){
      add(button(t,t==filter){filter=t;offset=0;home()}.apply{isSingleLine=true},-2)
     }
    },FrameLayout.LayoutParams(-2,-2))
   })
  }
  summary.add(button("×"){pendingSearch=0;smart=null;offset=0;load()}.apply{contentDescription="返回本地查询"},42)
  panel.add(summary)
  grid.clipToPadding=true
  grid.setPadding(0,dp(4),0,dp(8))
  grid.setOnItemClickListener{_,_,i,_->current.getOrNull(i)?.let{detail(it)}}
  panel.add(if(page=="藏书")PullShelf(this,grid)else grid,-1,0,1f);panel.add(nav)
  input.addTextChangedListener(object:TextWatcher{
   override fun afterTextChanged(s:Editable?){pendingSearch=0;q=s.toString();offset=0;load()}
   override fun beforeTextChanged(s:CharSequence?,a:Int,b:Int,c:Int){}
   override fun onTextChanged(s:CharSequence?,a:Int,b:Int,c:Int){}
  })
  input.setOnEditorActionListener{_,_,_->smart=null;offset=0;load(true);true}
  refreshCatalog={load()}
  load()
 }
}
