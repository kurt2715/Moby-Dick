package local.mobydick.app

import android.view.*
import android.widget.*
import kotlin.math.abs

/** Intercept only drags beginning at the top of the book grid. */
class PullShelf(private val shelf:Shelf, private val grid:GridView):FrameLayout(shelf) {
 private val slop=ViewConfiguration.get(context).scaledTouchSlop
 private val threshold=shelf.dp(76)
 private val hint=shelf.label("下拉同步",14,true).apply{
  gravity=Gravity.CENTER
  visibility=INVISIBLE
  background=shelf.round(shelf.card)
 }
 private var startX=0f
 private var startY=0f
 private var eligible=false
 init{
  addView(grid,LayoutParams(-1,-1))
  addView(hint,LayoutParams(-1,shelf.dp(40)))
 }
 override fun onInterceptTouchEvent(e:MotionEvent):Boolean {
  when(e.actionMasked){
   MotionEvent.ACTION_DOWN->{
    eligible=!grid.canScrollVertically(-1)
    startX=e.x;startY=e.y
   }
   MotionEvent.ACTION_MOVE->{
    val dy=e.y-startY
    if(dy < -slop || abs(e.x-startX)>slop && abs(e.x-startX)>dy)eligible=false
    if(eligible && dy>slop && !grid.canScrollVertically(-1))return true
   }
   MotionEvent.ACTION_POINTER_DOWN->eligible=false
  }
  return false
 }
 override fun onTouchEvent(e:MotionEvent):Boolean{
  val dy=(e.y-startY).coerceAtLeast(0f)
  when(e.actionMasked){
   MotionEvent.ACTION_MOVE->if(eligible){
    hint.visibility=VISIBLE
    hint.text=if(dy>=threshold)"松开同步" else "下拉同步"
    grid.translationY=(dy*0.6f).coerceAtMost(shelf.dp(60).toFloat())
   }
   MotionEvent.ACTION_UP,MotionEvent.ACTION_CANCEL,MotionEvent.ACTION_POINTER_DOWN->{
    hint.visibility=INVISIBLE
    grid.translationY=0f
    if(e.actionMasked==MotionEvent.ACTION_UP&&eligible&&dy>=threshold){
     if(shelf.googleReady()&&!shelf.busy.get())shelf.toast("正在同步…")
     shelf.sync(true)
    }
    eligible=false
   }
  }
  return true
 }
}
