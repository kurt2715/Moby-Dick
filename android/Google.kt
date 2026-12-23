@file:Suppress("DEPRECATION")
package local.mobydick.app

import android.accounts.*
import android.app.Activity
import android.content.*
import android.os.Bundle
import android.widget.LinearLayout
import java.net.*

const val GOOGLE_PICK=901
private const val GOOGLE="com.google"
private const val SCOPES="oauth2:https://www.googleapis.com/auth/spreadsheets https://www.googleapis.com/auth/script.external_request"
private const val REAUTH="请在设置中重新授权 Google 账号"
private val Context.login get()=getSharedPreferences("google",Context.MODE_PRIVATE)
fun Context.googleReady()=login.contains("name")&&login.contains("deployment")

fun Shelf.googleSettings(v:LinearLayout){
 val id=field("Apps Script API 部署 ID")
 id.setText(login.getString("deployment",""))
 v.add(label("Google 同步",18,true))
 v.add(label(login.getString("name",null)?:"未登录 · 仅使用本地数据"))
 v.add(id)
 v.add(button("选择 Google 账号并授权"){
  val value=id.text.toString().trim()
  if(!validDeployment(value))toast("请填写部署 ID，不要填写网址")
  else runCatching{
   login.edit().putString("pending",value).apply()
   startActivityForResult(AccountManager.newChooseAccountIntent(null,null,arrayOf(GOOGLE),null,null,null,null),GOOGLE_PICK)
  }.onFailure{toast("无法选择账号，请检查 Google Play 服务")}
 })
 if(googleReady())v.add(button("退出登录并停止同步"){
  login.edit().remove("name").remove("pending").apply()
  home()
 })
}

fun Shelf.onAccount(code:Int,data:Intent?){
 val name=data?.getStringExtra(AccountManager.KEY_ACCOUNT_NAME)
 val id=login.getString("pending",null)?:return
 if(code!=Activity.RESULT_OK||name.isNullOrBlank()||data.getStringExtra(AccountManager.KEY_ACCOUNT_TYPE)!=GOOGLE){
  login.edit().remove("pending").apply()
  return toast("已取消登录")
 }
 runCatching{
  AccountManager.get(this).getAuthToken(Account(name,GOOGLE),SCOPES,Bundle(),this,{future->
   if(isDestroyed||login.getString("pending",null)!=id)return@getAuthToken
   val token=runCatching{future.result.getString(AccountManager.KEY_AUTHTOKEN)}.getOrNull()
   if(token.isNullOrBlank()){
    login.edit().remove("pending").apply()
    toast("未获得 Google 授权，请检查账号和 OAuth 客户端")
   }else{
    login.edit().remove("pending").putString("deployment",id).putString("name",name).apply()
    home()
    sync(true)
   }
  },null)
 }.onFailure{toast(REAUTH)}
}

fun validDeployment(id:String)=id.matches(Regex("[a-zA-Z0-9_-]{10,256}"))
fun whaleRequest(arg:J)=J().put("function","whale").put("parameters",A().put(arg))
fun whaleResult(envelope:J):J{
 if(envelope.has("error"))error("Apps Script 执行失败，请检查部署和权限")
 val result=envelope.optJSONObject("response")?.optJSONObject("result")?:error("服务返回格式异常")
 if(result.has("error"))error(result.s("error").take(100))
 return result
}
fun Context.runWhale(arg:J):J{
 val config=login.all
 val id=config["deployment"] as? String
 val name=config["name"] as? String
 require(id!=null&&validDeployment(id)&&!name.isNullOrBlank()){REAUTH}
 val manager=AccountManager.get(this)
 val body=whaleRequest(arg).toString().toByteArray()
 repeat(2){attempt->
  val token=runCatching{
   manager.getAuthToken(Account(name,GOOGLE),SCOPES,Bundle(),false,null,null).result.getString(AccountManager.KEY_AUTHTOKEN)
  }.getOrNull()
  check(!token.isNullOrBlank()&&login.getString("name",null)==name&&login.getString("deployment",null)==id){REAUTH}
  val c=URL("https://script.googleapis.com/v1/scripts/$id:run").openConnection() as HttpURLConnection
  try{
   c.instanceFollowRedirects=false
   c.connectTimeout=12000;c.readTimeout=45000;c.requestMethod="POST";c.doOutput=true
   c.setRequestProperty("Content-Type","application/json; charset=UTF-8")
   c.setRequestProperty("Authorization","Bearer $token")
   c.setFixedLengthStreamingMode(body.size)
   c.outputStream.use{it.write(body)}
   when(val code=c.responseCode){
    200->return whaleResult(J(c.inputStream.bufferedReader().use{it.readText()}))
    401->{manager.invalidateAuthToken(GOOGLE,token);if(attempt>0)error(REAUTH)}
    403->error("无访问权限，请检查 Google 项目和授权范围")
    404->error("找不到 API 部署，请核对部署 ID")
    else->error("Google 服务请求失败 ($code)")
   }
  }finally{c.disconnect()}
 }
 error(REAUTH)
}
