@file:Suppress("DEPRECATION")
package local.mobydick.app

import android.accounts.*
import android.app.Activity
import android.content.*
import android.os.Bundle
import android.app.AlertDialog
import java.net.*

const val GOOGLE_PICK=901
private const val GOOGLE="com.google"
private const val SCOPES="oauth2:https://www.googleapis.com/auth/spreadsheets https://www.googleapis.com/auth/script.external_request"
private const val REAUTH="请在设置中重新授权 Google 账号"
private val Context.login get()=getSharedPreferences("google",Context.MODE_PRIVATE)
fun Context.googleReady()=login.contains("name")&&login.contains("deployment")

fun Shelf.googleAccount(){
 val value=login.getString("deployment",null)?.takeIf(::validDeployment) ?: runCatching { assets.open("deployment.txt").bufferedReader().use{it.readText().trim()} }.getOrDefault("")
 if(!googleReady()){
  if(!validDeployment(value))toast("此安装包未配置同步服务，请安装个人配置版")
  else runCatching{
   login.edit().putString("pending",value).apply()
   startActivityForResult(AccountManager.newChooseAccountIntent(null,null,arrayOf(GOOGLE),null,null,null,null),GOOGLE_PICK)
  }.onFailure{toast("无法选择账号，请检查 Google Play 服务")}
 }else{
  AlertDialog.Builder(this).setTitle("Google 账号")
   .setMessage(login.getString("name","").orEmpty()+"\n退出后保留本地藏书，停止 Google 同步、豆瓣补全与 Gemini 查询。")
   .setNegativeButton("取消",null)
   .setPositiveButton("退出登录"){_,_->
    login.edit().remove("name").remove("pending").apply()
    syncMessage=""
    home()
   }.show()
 }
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
   manager.getAuthToken(Account(name,GOOGLE),SCOPES,Bundle(),false,null,null).getResult(20,java.util.concurrent.TimeUnit.SECONDS).getString(AccountManager.KEY_AUTHTOKEN)
  }.getOrElse{if(it is java.io.IOException)throw it else error(REAUTH)}
  check(!token.isNullOrBlank()&&login.getString("name",null)==name&&login.getString("deployment",null)==id){REAUTH}
  val c=URL("https://script.googleapis.com/v1/scripts/$id:run").openConnection() as HttpURLConnection
  try{
   c.instanceFollowRedirects=false
   c.connectTimeout=12000;c.readTimeout=if(arg.s("op")=="ai")90000 else 45000;c.requestMethod="POST";c.doOutput=true
   c.setRequestProperty("Content-Type","application/json; charset=UTF-8")
   c.setRequestProperty("Authorization","Bearer $token")
   c.setFixedLengthStreamingMode(body.size)
   c.outputStream.use{it.write(body)}
   val status=c.responseCode
   when(val code=status){
    200->return whaleResult(J(c.inputStream.bufferedReader().use{it.readText()}))
    401->{manager.invalidateAuthToken(GOOGLE,token);if(attempt>0)error(REAUTH)}
    429->error("Google 请求过于频繁，请稍后再试")
    in 500..599->error("Google 服务繁忙（$code）")
    403->error("无访问权限，请检查 Google 项目和授权范围")
    404->error("同步服务暂时不可用，请检查应用版本")
    else->error("Google 服务请求失败 ($code)")
   }
  }finally{c.disconnect()}
 }
 error(REAUTH)
}

fun newerVersion(tag:String,current:String):Boolean {
 fun parts(s:String)=s.removePrefix("v").substringBefore("-").split(".").map{it.toIntOrNull()?:-1}
 val a=parts(tag)
 val b=parts(current)
 require(a.size in 2..3 && a.all{it>=0} && '-' !in tag){"版本号无效"}
 for(i in 0..2){
  val x=a.getOrElse(i){0}
  val y=b.getOrElse(i){0}
  if(x!=y)return x>y
 }
 return '-' in current
}
