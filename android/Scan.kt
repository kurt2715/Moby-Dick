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
    val s=Regex("(?<![0-9])(?:97[89][0-9]{10}|[0-9]{9}[0-9X])(?![0-9])").find(raw.uppercase().replace(Regex("ISBN[- ]?(13|10)[:： ]+"),"").replace(Regex("[\\s-]"),""))?.value?:return null
    if(s.length==10 && s.withIndex().sumOf{(10-it.index)*(if(it.value=='X')10 else it.value.digitToInt())}%11!=0)return null
    val stem=if(s.length==10)"978"+s.take(9) else s.take(12)
    val result=stem+((10-stem.withIndex().sumOf{it.value.digitToInt()*(1+it.index%2*2)}%10)%10)
    return result.takeIf{s.length==10||s==result}
}

// Camera display orientation does not rotate the NV21 luminance plane.
fun decodeFrame(y:ByteArray,w:Int,h:Int,portrait:Boolean):String?{
    fun decode(data:ByteArray,width:Int,height:Int):String?{
        val src=PlanarYUVLuminanceSource(data,width,height,0,0,width,height,false)
        val bitmap=BinaryBitmap(com.google.zxing.common.HybridBinarizer(src))
        for(format in listOf(BarcodeFormat.EAN_13,BarcodeFormat.QR_CODE)){
            val hints=mapOf(DecodeHintType.TRY_HARDER to true,DecodeHintType.POSSIBLE_FORMATS to listOf(format))
            try{isbn(MultiFormatReader().decode(bitmap,hints).text)?.let{return it}}
            catch(_:ReaderException){}
        }
        return null
    }
    if(!portrait)decode(y,w,h)?.let{return it}
    val rotated=ByteArray(w*h)
    for(row in 0 until h)for(col in 0 until w)rotated[col*h+h-1-row]=y[row*w+col]
    return decode(rotated,h,w)?:if(portrait)decode(y,w,h) else null
}

class ScanGuide(owner:Activity):View(owner){
    private val stroke=Paint(Paint.ANTI_ALIAS_FLAG).apply{
        color=Color.WHITE
        strokeWidth=resources.displayMetrics.density*3
        strokeCap=Paint.Cap.ROUND
    }
    private val outline=Paint(stroke).apply{
        color=0x88000000.toInt()
        strokeWidth+=resources.displayMetrics.density*1.5f
    }
    override fun onDraw(canvas:Canvas){
        val halfW=width*0.41f
        val halfH=minOf(height*0.34f,halfW*0.46f)
        val arm=minOf(halfW*0.14f,halfH*0.45f)
        for(dx in listOf(-1,1))for(dy in listOf(-1,1)){
            val x=width/2f+dx*halfW
            val y=height/2f+dy*halfH
            canvas.drawLine(x,y,x-dx*arm,y,outline)
            canvas.drawLine(x,y,x,y-dy*arm,outline)
            canvas.drawLine(x,y,x-dx*arm,y,stroke)
            canvas.drawLine(x,y,x,y-dy*arm,stroke)
        }
    }
}

class Scanner(val owner:Activity,val error:(String)->Unit,val found:(String)->Unit):TextureView(owner),TextureView.SurfaceTextureListener{
    private var cam:Camera?=null
    private val queue=Executors.newSingleThreadExecutor()
    private val busy=AtomicBoolean()
    init{surfaceTextureListener=this}
    override fun onSurfaceTextureAvailable(s:SurfaceTexture,w:Int,h:Int){start()}
    private var aspect=1f
    private fun fit(w:Int,h:Int){
        if(w<=0||h<=0)return
        val ratio=aspect*h/w
        setTransform(Matrix().apply{setScale(maxOf(1f,ratio),maxOf(1f,1f/ratio),w/2f,h/2f)})
    }
    override fun onSurfaceTextureSizeChanged(s:SurfaceTexture,w:Int,h:Int){fit(w,h)}
    override fun onSurfaceTextureUpdated(s:SurfaceTexture){}
    override fun onSurfaceTextureDestroyed(s:SurfaceTexture):Boolean{stop();queue.shutdown();return true}
    fun stop(){cam?.apply{setPreviewCallback(null);stopPreview();release()};cam=null}
    fun dispose(){stop();queue.shutdown()}
    fun finish(done:()->Unit){
        cam?.setPreviewCallback(null)
        if(queue.isShutdown){done();return}
        // Post after the last result, without invalidating its camera identity.
        queue.execute{owner.runOnUiThread{stop();done()}}
    }
    fun flash(){runCatching{cam?.apply{parameters=parameters.apply{flashMode=if(flashMode=="torch")"off" else "torch"}}}.onFailure{error("补光灯不可用")}}
    fun start(){
        if(cam!=null||!isAvailable||queue.isShutdown||owner.checkSelfPermission(android.Manifest.permission.CAMERA)!=android.content.pm.PackageManager.PERMISSION_GRANTED)return
        try{
            val c=Camera.open()
            cam=c
            val info=Camera.CameraInfo()
            Camera.getCameraInfo(0,info)
            val angle=(info.orientation-owner.windowManager.defaultDisplay.rotation*90+360)%360
            c.setDisplayOrientation(angle)
            c.parameters=c.parameters.apply{
                if("continuous-picture" in supportedFocusModes)focusMode="continuous-picture"
                supportedPreviewSizes.minByOrNull{kotlin.math.abs(it.width-1280)}?.let{setPreviewSize(it.width,it.height)}
            }
            val size=c.parameters.previewSize
            aspect=if(angle%180==0)size.width.toFloat()/size.height else size.height.toFloat()/size.width
            fit(width,height)
            c.setPreviewTexture(surfaceTexture)
            c.setPreviewCallback{bytes,_->
                if(bytes!=null&&busy.compareAndSet(false,true)){
                    val y=bytes.copyOf(size.width*size.height)
                    queue.execute{
                        try{
                            decodeFrame(y,size.width,size.height,angle%180!=0)?.let{v->owner.runOnUiThread{if(cam===c)found(v)}}
                        }catch(_:Exception){owner.runOnUiThread{if(cam===c)error("画面识别失败，请手动输入 ISBN")}}finally{busy.set(false)}
                    }
                }
            }
            c.startPreview()
        }catch(_:Exception){stop();error("相机不可用，请手动输入 ISBN")}
    }
}
