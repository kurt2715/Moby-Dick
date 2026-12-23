@file:Suppress("DEPRECATION")
package local.mobydick.app

import android.hardware.Camera
import android.app.Activity
import android.graphics.*
import android.view.*
import com.google.zxing.*
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

fun isbn(raw:String):String? {
    val s=Regex("(?<![0-9])(?:97[89][0-9]{10}|[0-9]{9}[0-9X])(?![0-9])").find(raw.uppercase().replace(Regex("[\\s-]"),""))?.value?:return null
    if(s.length==10 && s.withIndex().sumOf{(10-it.index)*(if(it.value=='X')10 else it.value.digitToInt())}%11!=0)return null
    val stem=if(s.length==10)"978"+s.take(9) else s.take(12)
    val result=stem+((10-stem.withIndex().sumOf{it.value.digitToInt()*(1+it.index%2*2)}%10)%10)
    return result.takeIf{s.length==10||s==result}
}

class Scanner(val owner:Activity,val error:(String)->Unit,val found:(String)->Unit):TextureView(owner),TextureView.SurfaceTextureListener{
    private var cam:Camera?=null
    private val queue=Executors.newSingleThreadExecutor()
    private val busy=AtomicBoolean()
    init{surfaceTextureListener=this}
    override fun onSurfaceTextureAvailable(s:SurfaceTexture,w:Int,h:Int){start()}
    override fun onSurfaceTextureSizeChanged(s:SurfaceTexture,w:Int,h:Int){}
    override fun onSurfaceTextureUpdated(s:SurfaceTexture){}
    override fun onSurfaceTextureDestroyed(s:SurfaceTexture):Boolean{stop();queue.shutdown();return true}
    fun stop(){cam?.apply{setPreviewCallback(null);stopPreview();release()};cam=null}
    fun flash(){runCatching{cam?.apply{parameters=parameters.apply{flashMode=if(flashMode=="torch")"off" else "torch"}}}.onFailure{error("补光灯不可用")}}
    fun start(){
        if(cam!=null||!isAvailable||queue.isShutdown||owner.checkSelfPermission(android.Manifest.permission.CAMERA)!=android.content.pm.PackageManager.PERMISSION_GRANTED)return
        try{
            val c=Camera.open()
            cam=c
            val info=Camera.CameraInfo()
            Camera.getCameraInfo(0,info)
            c.setDisplayOrientation((info.orientation-owner.windowManager.defaultDisplay.rotation*90+360)%360)
            c.parameters=c.parameters.apply{
                if("continuous-picture" in supportedFocusModes)focusMode="continuous-picture"
                supportedPreviewSizes.minByOrNull{kotlin.math.abs(it.width-1280)}?.let{setPreviewSize(it.width,it.height)}
            }
            val size=c.parameters.previewSize
            c.setPreviewTexture(surfaceTexture)
            c.setPreviewCallback{bytes,_->
                if(bytes!=null&&busy.compareAndSet(false,true)){
                    val y=bytes.copyOf(size.width*size.height)
                    queue.execute{
                        try{
                            val reader=MultiFormatReader()
                            val src=PlanarYUVLuminanceSource(y,size.width,size.height,0,0,size.width,size.height,false)
                            val hints=mapOf(DecodeHintType.TRY_HARDER to true,DecodeHintType.POSSIBLE_FORMATS to listOf(BarcodeFormat.EAN_13,BarcodeFormat.QR_CODE))
                            val code=reader.decode(BinaryBitmap(com.google.zxing.common.HybridBinarizer(src)),hints).text
                            isbn(code)?.let{v->owner.runOnUiThread{if(cam===c)found(v)}}
                        }catch(_:Exception){}finally{busy.set(false)}
                    }
                }
            }
            c.startPreview()
        }catch(_:Exception){stop();error("相机不可用，请手动输入 ISBN")}
    }
}
