package local.mobydick.app

import android.content.Context
import android.content.res.Configuration
import android.graphics.*
import android.view.View
import kotlin.math.*

/** Vector version of the original web stamp. */
class ReadingSeal(context:Context,val state:String):View(context){
 private val pen=Paint(Paint.ANTI_ALIAS_FLAG)
 private val dark=resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK==Configuration.UI_MODE_NIGHT_YES
 private val ink=Color.parseColor(when(state){
  "已读"->if(dark)"#ff9da8" else "#a3293a"
  "在读"->if(dark)"#89e3c3" else "#176452"
  else->if(dark)"#9fd2ff" else "#245b89"
 })
 private val angle=when(state){"已读"->-10f;"在读"->-3f;else->5f}
 private val paper=if(dark)Color.rgb(15,30,41) else Color.WHITE
 init{
  contentDescription="阅读状态 $state"
  pen.typeface=Typeface.create("serif",Typeface.BOLD)
  pen.textSize=24f
  pen.textAlign=Paint.Align.CENTER
 }
 private companion object{
  val stamps=android.util.LruCache<String,Bitmap>(6)
 }
 override fun onDraw(c:Canvas){
  if(width==0||height==0)return
  if(width>512||height>512){paintStamp(c);return}
  val key="$state-$dark-$width-$height"
  val stamp=stamps.get(key)?:Bitmap.createBitmap(width,height,Bitmap.Config.ARGB_8888).also{
   paintStamp(Canvas(it))
   stamps.put(key,it)
  }
  c.drawBitmap(stamp,0f,0f,null)
 }
 private fun paintStamp(c:Canvas){
  c.save()
  val unit=min(width,height)/86f
  c.translate(width/2f,height/2f)
  c.scale(unit,unit)
  c.rotate(angle)
  pen.style=Paint.Style.FILL
  pen.color=paper;pen.alpha=200
  c.drawCircle(0f,0f,38f,pen)
  pen.color=ink;pen.alpha=20
  c.drawCircle(0f,0f,38f,pen)
  pen.alpha=222
  for(i in 0 until 36){
   val a=i*PI/18
   c.drawCircle(35f*cos(a).toFloat(),35f*sin(a).toFloat(),1.6f,pen)
  }
  pen.style=Paint.Style.STROKE;pen.strokeWidth=1.2f;pen.alpha=175
  c.drawCircle(0f,0f,30f,pen);c.drawCircle(0f,0f,27f,pen)
  c.rotate(-13f)
  pen.style=Paint.Style.FILL;pen.color=paper;pen.alpha=224
  c.drawRect(-38f,-16f,38f,16f,pen)
  pen.color=ink;pen.strokeWidth=2f
  c.drawLine(-38f,-16f,38f,-16f,pen);c.drawLine(-38f,16f,38f,16f,pen)
  c.drawText(state,0f,-(pen.ascent()+pen.descent())/2,pen)
  c.restore()
 }
}
