import static local.mobydick.app.GoogleKt.*;
import org.json.JSONObject;
public class GoogleChecks {
 public static void main(String[] args) {
  if(validDeployment("https://example.org")||validDeployment("abc/abcdefg")||!validDeployment("AKfycb_abc-123"))throw new AssertionError();
  JSONObject request=whaleRequest(new JSONObject().put("op","sync"));
  if(!request.similar(new JSONObject("{\"function\":\"whale\",\"parameters\":[{\"op\":\"sync\"}]}")))throw new AssertionError();
  if(whaleResult(new JSONObject("{\"response\":{\"result\":{\"cursor\":23}}}")).getInt("cursor")!=23)throw new AssertionError();
  for(String bad:new String[]{"{}","{\"error\":{}}","{\"response\":{\"result\":{\"error\":\"sync failed\"}}}"}){
   try{whaleResult(new JSONObject(bad));throw new AssertionError();}
   catch(IllegalStateException expected){}
  }
  System.out.println("Google API envelope checks passed");
 }
}
