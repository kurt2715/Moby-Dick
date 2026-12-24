package local.mobydick.probe;
import android.app.*;
import android.os.*;
import android.view.*;
import android.view.inspector.WindowInspector;
import android.widget.*;
import java.util.*;
import java.util.concurrent.*;
import java.util.function.*;
import org.json.*;

public final class Probe extends Instrumentation {
 Activity a;
 final JSONObject metrics=new JSONObject();
 final String pkg="local.mobydick.validationv1";
 public void onCreate(Bundle args){super.onCreate(args);start();}
 View find(View v,Predicate<View> match){
  if(v.getVisibility()!=View.VISIBLE)return null;
  if(match.test(v))return v;
  if(v instanceof ViewGroup){
   ViewGroup g=(ViewGroup)v;
   for(int i=0;i<g.getChildCount();i++){View child=find(g.getChildAt(i),match);if(child!=null)return child;}
  }
  return null;
 }
 View find(Predicate<View> match){
  for(View v:WindowInspector.getGlobalWindowViews()){View r=find(v,match);if(r!=null)return r;}
  return null;
 }
 View text(String s){return find(v->v instanceof TextView && !(v instanceof EditText) && ((TextView)v).getText().toString().startsWith(s));}
 EditText field(String hint){return (EditText)find(v->v instanceof EditText && String.valueOf(((EditText)v).getHint()).startsWith(hint));}
 GridView grid(){return (GridView)find(v->v instanceof GridView);}
 void click(String s){View v=text(s);while(v!=null && !v.isClickable() && v.getParent() instanceof View)v=(View)v.getParent();if(v==null || !v.performClick())throw new AssertionError("missing button "+s);}
 void first(){GridView g=grid();g.performItemClick(g.getChildAt(0),0,0);}
 void measure(String k,Runnable action,String expected)throws Exception {
  CountDownLatch done=new CountDownLatch(1);
  long[] t=new long[2];
  Throwable[] err={null};
  runOnMainSync(()->{
   try{
    View root=a.getWindow().getDecorView();
    root.getViewTreeObserver().addOnPreDrawListener(new ViewTreeObserver.OnPreDrawListener(){
     public boolean onPreDraw(){
      if(text(expected)!=null && text("确认保存")==null){
       root.getViewTreeObserver().removeOnPreDrawListener(this);
       root.getViewTreeObserver().registerFrameCommitCallback(()->{t[1]=System.nanoTime();done.countDown();});
      }
      return true;
     }
    });
    t[0]=System.nanoTime();action.run();root.invalidate();
   }catch(Throwable e){err[0]=e;done.countDown();}
  });
  if(!done.await(5,TimeUnit.SECONDS))throw new AssertionError(k+" timeout "+expected);
  if(err[0]!=null)throw new AssertionError(err[0]);
  if(k!=null)metrics.accumulate(k,(t[1]-t[0])/1e6);
  SystemClock.sleep(90);
 }
 void memory(String k)throws Exception{
  Debug.MemoryInfo info=new Debug.MemoryInfo();Debug.getMemoryInfo(info);
  metrics.accumulate(k,info.getTotalPss()*1024/1e6);
 }
 void scroll()throws Exception{
  CountDownLatch done=new CountDownLatch(1);
  ArrayList<Long> frames=new ArrayList<>();
  runOnMainSync(()->{
   GridView g=grid();
   Choreographer.getInstance().postFrameCallback(new Choreographer.FrameCallback(){
    int n;
    public void doFrame(long now){
     if(n++>=360){done.countDown();return;}
     g.scrollListBy((n/100)%2==0?24:-24);
     g.getViewTreeObserver().registerFrameCommitCallback(()->frames.add(System.nanoTime()));
     Choreographer.getInstance().postFrameCallback(this);
    }
   });
  });
  if(!done.await(12,TimeUnit.SECONDS))throw new AssertionError("scroll timeout");
  waitForIdleSync();
  metrics.put("fps",(frames.size()-1)*1e9/(frames.get(frames.size()-1)-frames.get(0)));
  runOnMainSync(()->grid().setSelection(0));
  SystemClock.sleep(400);
 }
 public void onStart(){
  Bundle result=new Bundle();
  try{
   if(!getTargetContext().getPackageName().equals(pkg))throw new AssertionError("isolated only");
   a=startActivitySync(new android.content.Intent().setClassName(pkg,"local.mobydick.app.Shelf").addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK));
   runOnMainSync(()->a.getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON));
   SystemClock.sleep(15000);
   runOnMainSync(()->{if(text("10000 条")==null)throw new AssertionError("fixture");});
   memory("idle_MB");long start=android.os.Process.getElapsedCpuTime();SystemClock.sleep(4000);
   metrics.put("idle_CPU",(android.os.Process.getElapsedCpuTime()-start)/40.0);
   scroll();
   for(int i=0;i<20;i++){
    String title="藏书测试第"+(8000+i)+"卷";
    measure("search",()->field("搜索").setText(title),title);
    measure("detail",this::first,"‹ 返回");
    measure(null,()->click("‹ 返回"),title);
    measure(null,()->field("搜索").setText(""),"10000 条");
    measure("filter",()->click("在读"),"3333 条");
    measure(null,()->click("全部"),"10000 条");
    measure("switch",()->click("想买"),"0 条");
    measure("switch",()->click("藏书"),"10000 条");
    if(i%5==0)memory("active_MB");
   }
   result.putString("part",metrics.toString());sendStatus(1,result);
   for(int i=0;i<20;i++){
    String name="录入样例"+i;
    for(String kind:new String[]{"insert","edit"}){
     boolean add=kind.equals("insert");

     runOnMainSync(()->click(add?"＋ 新增":"编辑"));
     SystemClock.sleep(320);
     String label=name+(add?"新":"修");
     runOnMainSync(()->field("书名").setText(label));
     SystemClock.sleep(100);
     measure(kind,()->click("确认保存"),label);
    }
    measure(null,()->click("‹ 返回"),name+"修");
    if(i%5==0)memory("active_MB");
   }
   runOnMainSync(()->click("扫码"));SystemClock.sleep(900);
   for(int i=0;i<20;i++){
    String raw="9789900000"+String.format(Locale.ROOT,"%02d",i);
    int sum=0;for(int j=0;j<12;j++)sum+=(raw.charAt(j)-48)*(1+2*(j%2));
    String code=raw+((10-sum%10)%10);
    runOnMainSync(()->field("手动输入").setText(code));
    SystemClock.sleep(60);
    measure("scan",()->click("暂存"),code+" · 已暂存");
   }
   measure(null,()->click("结束扫描"),"20 条");
   SystemClock.sleep(15000);memory("post_idle_MB");
   result.putString("samples",metrics.toString());sendStatus(2,result);
   SystemClock.sleep(15000);memory("idle_30s_MB");
   SystemClock.sleep(30000);memory("idle_60s_MB");
   result.putString("report",metrics.toString());
   finish(Activity.RESULT_OK,result);
  }catch(Throwable e){result.putString("error",android.util.Log.getStackTraceString(e));result.putString("partial",metrics.toString());finish(Activity.RESULT_CANCELED,result);}
 }
}
