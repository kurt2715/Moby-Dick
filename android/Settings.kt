package local.mobydick.app

import android.graphics.*
import android.view.*
import android.widget.*
import kotlin.math.*

private val Shelf.sea get()=Color.parseColor(if(dark)"#081824" else "#FAFAF6")
private val Shelf.foam get()=Color.parseColor(if(dark)"#62E5DB" else "#006866")
private val Shelf.quiet get()=Color.parseColor(if(dark)"#AEC1CB" else "#546972")

private class LineIcon(owner:Shelf,val name:String,val tint:Int):View(owner){
 private val pen=Paint(Paint.ANTI_ALIAS_FLAG).apply{
  color=tint;style=Paint.Style.STROKE;strokeWidth=1.65f
  strokeCap=Paint.Cap.ROUND;strokeJoin=Paint.Join.ROUND
 }
 override fun onDraw(c:Canvas){
  c.scale(width/24f,height/24f)
  val p=Path()
  fun lines(vararg xy:Int){
   p.moveTo(xy[0].toFloat(),xy[1].toFloat())
   for(i in 2 until xy.size step 2)p.lineTo(xy[i].toFloat(),xy[i+1].toFloat())
  }
  when(name){
   "账号"->{
    c.drawCircle(12f,7f,4f,pen)
    p.moveTo(4f,21f);p.cubicTo(4f,11f,20f,11f,20f,21f);p.close()
   }
   "回收站"->{
    lines(3,6,21,6);lines(9,6,9,3,15,3,15,6);lines(5,6,6,21,18,21,19,6)
    lines(10,10,10,17);lines(14,10,14,17)
   }
   "更新"->{
    c.drawArc(3f,3f,21f,21f,198f,130f,false,pen)
    c.drawArc(3f,3f,21f,21f,18f,130f,false,pen)
    lines(20,2,20,7,15,7);lines(4,22,4,17,9,17)
   }
   "同步"->{
    p.moveTo(6f,19f);p.cubicTo(0f,19f,0f,10f,5f,10f)
    p.cubicTo(6f,2f,17f,2f,18f,10f);p.cubicTo(24f,10f,24f,19f,18f,19f);p.close()
   }
   "藏书"->{
    lines(12,6,12,21)
    for(x in listOf(2f,22f)){
     p.moveTo(12f,6f);p.quadTo((12+x)/2,3f,x,4f);p.lineTo(x,18f);p.quadTo((12+x)/2,17f,12f,21f)
    }
   }
   "想买"->{
    p.moveTo(12f,21f);p.cubicTo(-9f,7f,8f,-2f,12f,7f);p.cubicTo(16f,-2f,33f,7f,12f,21f)
   }
   "扫码"->{
    lines(3,8,3,3,8,3);lines(16,3,21,3,21,8);lines(21,16,21,21,16,21)
    lines(8,21,3,21,3,16);lines(5,12,19,12)
   }
   "待确认"->{c.drawCircle(12f,12f,9.5f,pen);lines(7,12,11,16,17,9)}
   "设置"->{
    for(i in 0..47){
     val r=if(i%6 in 1..3)10.5 else 8.4
     val a=i*PI/24
     val x=(12+r*cos(a)).toFloat();val y=(12+r*sin(a)).toFloat()
     if(i==0)p.moveTo(x,y)else p.lineTo(x,y)
    }
    p.close();c.drawCircle(12f,12f,3.5f,pen)
   }
  }
  c.drawPath(p,pen)
 }
}

private class Waves(owner:Shelf):View(owner){
 private val pen=Paint(Paint.ANTI_ALIAS_FLAG).apply{
  color=owner.foam;alpha=48;style=Paint.Style.STROKE;strokeWidth=resources.displayMetrics.density*0.55f
 }
 override fun onDraw(c:Canvas){
  val path=Path()
  for(i in 0..11){
   for(x in 0..width step 2){
    val u=x.toDouble()/width
    val y=(height*(0.52+0.019*i+sin(11*u+i*0.11)*0.08+cos(u*18)*0.03)).toFloat()
    if(x==0)path.moveTo(0f,y)else path.lineTo(x.toFloat(),y)
   }
  }
  c.drawPath(path,pen)
 }
}

fun Shelf.bottomTabs()=box(true).apply{
 for(tab in listOf("藏书","想买","扫码","待确认","设置")){
  val tint=if(page==tab)foam else quiet
  add(box().apply{
   gravity=Gravity.CENTER;isSelected=page==tab
   add(LineIcon(this@bottomTabs,tab,tint),21,21)
   add(label(tab,11,isSelected).apply{setTextColor(tint);setPadding(0,dp(3),0,0)},-2)
   setOnClickListener{q="";offset=0;filter="全部";page=tab;home()}
  },0,54,1f)
 }
}

fun Shelf.settingsContent(panel:LinearLayout):LinearLayout{
 root.setBackgroundColor(sea)
 val v=box()
 panel.add(scroll(v),-1,0,1f)
 v.add(label("设置",23,true).apply{setPadding(dp(9),dp(14),0,0)})
 val size=(resources.configuration.screenHeightDp*0.19).toInt().coerceIn(118,184)
 v.add(FrameLayout(this).apply{
  addView(Waves(this@settingsContent),-1,-1)
  addView(ImageView(this@settingsContent).apply{
   val artwork=resources.getIdentifier("settings_whale","drawable",packageName)
   setImageResource(if(artwork!=0)artwork else applicationInfo.icon)
  },FrameLayout.LayoutParams(dp(size),dp(size),Gravity.CENTER))
 },-1,size)
 fun brand(s:String,sz:Int,spacing:Float)=label(s,sz).apply{
  gravity=Gravity.CENTER;letterSpacing=spacing;typeface=Typeface.SERIF
  setPadding(0,0,0,0)
 }
 v.add(brand("白鲸",35,0.09f))
 v.add(brand("MOBY DICK",14,0.24f))
 v.add(label(packageManager.getPackageInfo(packageName,0).versionName.orEmpty(),13).apply{
  gravity=Gravity.CENTER;setTextColor(quiet);setPadding(0,dp(7),0,dp(24))
 })
 val connected=googleReady()
 v.add(box(true).apply{
  setPadding(dp(13),dp(14),dp(4),dp(14))
  background=round(if(dark)Color.rgb(19,40,54) else Color.rgb(230,242,240)).apply{
   cornerRadius=dp(16).toFloat();setStroke(1,if(dark)0x405fd8cd else 0x30247472)
  }
  add(LineIcon(this@settingsContent,"同步",foam),28,28)
  add(box().apply{
   setPadding(dp(9),0,0,0)
   add(label("Google 同步",16,true))
   syncLabel=label(if(connected)syncMessage.ifBlank{"等待同步"} else "未登录 · 本地模式",13).apply{
    setTextColor(quiet);setPadding(dp(5),0,0,0)
   }
   add(syncLabel!!)
  },0,-2,1f)
  add(button(if(connected)"立即同步" else "登录 Google"){
   if(googleReady())sync(true)else googleAccount()
  }.apply{setTextColor(foam)},-2,48)
 })
 v.add(label("读取本地状态…",12).apply{
  countsLabel=this;setTextColor(quiet);gravity=Gravity.CENTER;setPadding(0,dp(9),0,dp(9))
 })
 fun row(icon:String,title:String,value:String="",action:()->Unit){
  v.add(box(true).apply{
   setPadding(dp(12),0,dp(10),0)
   add(LineIcon(this@settingsContent,icon,foam),22,22)
   add(label(title,16).apply{setPadding(dp(15),0,0,0)},0,-2,1f)
   if(value.isNotBlank())add(label(value,14).apply{setTextColor(quiet)},-2)
   add(label("›",22).apply{setTextColor(quiet)},-2)
   setOnClickListener{action()}
  },-1,61)
  v.addView(View(this).apply{setBackgroundColor(if(dark)0x32445f70 else 0x30247472)},-1,1)
 }
 row("账号","Google 账号",if(connected)"已登录" else "未登录"){googleAccount()}
 row("回收站","回收站"){page="回收站";home()}
 row("更新","检查更新"){updateCheck()}
 return v
}
