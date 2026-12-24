import static local.mobydick.app.CloudKt.*;
import static local.mobydick.app.GoogleKt.*;
import org.json.JSONObject;
public class GoogleChecks {
 @SuppressWarnings("unchecked")
 private static <E extends Throwable> String disconnect(Throwable cause) throws E {throw (E)cause;}
 public static void main(String[] args) {
  if(!"https://book.douban.com/subject/123/".equals(doubanSubject("http://book.douban.com/subject/123?x"))
      || doubanSubject("https://book.douban.com.example.org/subject/123")!=null
      || !referenceTerms("工具书").contains("词典"))throw new AssertionError();
  if(validDeployment("https://example.org")||validDeployment("abc/abcdefg")||!validDeployment("AKfycb_abc-123"))throw new AssertionError();
  if(newerVersion("v1.0.0","1.0.0") || newerVersion("v1.2.0","1.10.0") || !newerVersion("v1.0.0","0.6.10-rc1") || !newerVersion("v1.0.0","1.0.0-rc1"))throw new AssertionError();
  int[] tries={0};
  String afterRetry=readSearch(()->++tries[0]==1?disconnect(new java.net.SocketException()):"ok");
  if(tries[0]!=2||!"ok".equals(afterRetry))throw new AssertionError();
  tries[0]=0;
  try{
   readSearch(()->{tries[0]++;return disconnect(new java.net.SocketTimeoutException());});
   throw new AssertionError();
  }catch(Exception e){if(!(e instanceof java.net.SocketTimeoutException)||tries[0]!=1)throw new AssertionError();}
  JSONObject request=whaleRequest(new JSONObject().put("op","sync"));
  if(!request.similar(new JSONObject("{\"function\":\"whale\",\"parameters\":[{\"op\":\"sync\"}]}")))throw new AssertionError();
  if(whaleResult(new JSONObject("{\"response\":{\"result\":{\"cursor\":23}}}")).getInt("cursor")!=23)throw new AssertionError();
  for(String bad:new String[]{"{}","{\"error\":{}}","{\"response\":{\"result\":{\"error\":\"sync failed\"}}}"}){
   try{whaleResult(new JSONObject(bad));throw new AssertionError();}
   catch(IllegalStateException expected){}
  }
  var reply=new JSONObject("{\"ids\":[\"a\",\"b\",\"unknown\"],\"keywords\":[\"小说\"]}");
  var exact=local.mobydick.app.CloudKt.smartResult(reply,java.util.Set.of("a","b"));
  if(exact.getIds().size()!=2||!exact.getWords().isEmpty())throw new AssertionError("mixed results");
  reply.remove("ids");
  var related=local.mobydick.app.CloudKt.smartResult(reply,java.util.Set.of("a","b"));
  if(!related.getWords().equals(java.util.List.of("小说")))throw new AssertionError("keyword fallback");
  System.out.println("Google API envelope and AI result selection checks passed");
 }
}
