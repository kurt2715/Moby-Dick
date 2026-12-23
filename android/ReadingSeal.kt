package local.mobydick.app
import android.content.Context
import android.graphics.*
import android.view.View

/** Compact transparent bookplate. Display only. */
class ReadingSeal(context:Context,val state:String):View(context){
 private val pen=Paint(Paint.ANTI_ALIAS_FLAG).apply{strokeJoin=Paint.Join.ROUND;strokeCap=Paint.Cap.ROUND}
 private val whale=Path().apply{
  moveTo(6f,33f);quadTo(6f,19f,21f,19f)
  cubicTo(38f,17f,41f,33f,52f,32f)
  quadTo(57f,32f,58f,27f);quadTo(50f,27f,49f,18f)
  quadTo(57f,17f,60f,23f);quadTo(63f,16f,70f,17f)
  quadTo(70f,25f,62f,28f);cubicTo(61f,42f,44f,49f,28f,48f)
  quadTo(6f,48f,6f,33f);close()
 }
 private val mark=when(state){"已读"->"★";"在读"->"♢";"暂停"->"Ⅱ";"弃读"->"×";else->"zZ"}
 private val tint=Color.parseColor(when(state){"已读"->"#AB422B";"在读"->"#006F77";"暂停"->"#915719";"弃读"->"#755275";else->"#46637D"})
 init{contentDescription="阅读状态 $state"}
 override fun onDraw(c:Canvas){
  c.save();c.scale(width/72f,height/68f)
  // Only the artwork has a halo, leaving cover typography visible between strokes.
  pen.style=Paint.Style.STROKE;pen.strokeWidth=4.4f;pen.color=Color.argb(196,255,255,255);c.drawPath(whale,pen)
  pen.style=Paint.Style.FILL;pen.color=Color.argb(190,255,253,245);c.drawPath(whale,pen)
  pen.style=Paint.Style.STROKE;pen.strokeWidth=2.4f;pen.color=Color.rgb(23,61,80);c.drawPath(whale,pen)
  c.drawArc(6f,31f,16f,38f,22f,125f,false,pen)
  if(state=="在读")c.drawCircle(21f,31f,1.9f,pen) else c.drawArc(18f,29f,24f,33f,if(state=="已读")191f else 11f,158f,false,pen)
  c.drawArc(32f,32f,44f,42f,20f,143f,false,pen)
  pen.typeface=Typeface.DEFAULT_BOLD;pen.textAlign=Paint.Align.CENTER
  for(outline in listOf(true,false)){
   pen.color=if(outline)Color.WHITE else tint
   pen.style=if(outline)Paint.Style.STROKE else Paint.Style.FILL;pen.strokeWidth=4f
   pen.textSize=15f;c.drawText(mark,24f,14f,pen)
   pen.textSize=19f;c.drawText(state,36f,64f,pen)
  }
  c.restore()
 }
}
