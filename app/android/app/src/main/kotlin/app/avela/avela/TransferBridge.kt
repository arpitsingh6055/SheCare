package app.avela.avela

import android.app.Activity
import android.content.Intent
import android.content.ClipData
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.ByteArrayOutputStream

class TransferBridge(private val activity: Activity) {
    private var reply: MethodChannel.Result? = null
    private var output: ByteArray? = null
    private val pending get() = File(activity.cacheDir, "pending-backup.avela")
    fun handle(call: MethodCall, result: MethodChannel.Result): Boolean {
        try {
            when(call.method) {
                "pickBackup" -> {
                    if(reply != null) {result.error("BUSY", "A file operation is already open", null);return true}
                    reply=result
                    activity.startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        type="*/*";addCategory(Intent.CATEGORY_OPENABLE)
                    }, 101)
                }
                "pendingBackup" -> result.success(if(pending.exists()) pending.readBytes() else null)
                "clearPendingBackup" -> {pending.delete();result.success(null)}
                "saveFile" -> {
                    if(reply != null) {result.error("BUSY", "A file operation is already open", null);return true}
                    output=call.argument<ByteArray>("bytes") ?: throw IllegalArgumentException("Missing file")
                    reply=result
                    activity.startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                        type=call.argument<String>("mime") ?: "application/octet-stream"
                        addCategory(Intent.CATEGORY_OPENABLE)
                        putExtra(Intent.EXTRA_TITLE, call.argument<String>("name") ?: "avela-export")
                    },102)
                }
                "shareFile" -> {
                    val dir=File(activity.cacheDir,"shared").apply{mkdirs()}
                    val name=(call.argument<String>("name") ?: "snapshot.pdf").replace(Regex("[^a-zA-Z0-9._-]"),"_")
                    val file=File(dir,name);file.writeBytes(call.argument<ByteArray>("bytes")!!)
                    val uri=FileProvider.getUriForFile(activity,"${activity.packageName}.files",file)
                    activity.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).apply {
                        type=call.argument<String>("mime") ?: "application/pdf"
                        putExtra(Intent.EXTRA_STREAM,uri);clipData=ClipData.newRawUri("Shared snapshot",uri)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    },"Share your selected snapshot"))
                    result.success(null)
                }
                "renderPdf" -> {
                    val bytes=call.argument<ByteArray>("bytes")!!
                    val file=File(activity.cacheDir,"preview.pdf");file.writeBytes(bytes)
                    try {
                        val images=mutableListOf<ByteArray>()
                        ParcelFileDescriptor.open(file,ParcelFileDescriptor.MODE_READ_ONLY).use { fd ->
                            PdfRenderer(fd).use { renderer ->
                                if(renderer.pageCount>100)throw IllegalArgumentException("Report too long; choose a shorter range")
                                for(i in 0 until renderer.pageCount) renderer.openPage(i).use { page ->
                                    val width=850;val height=(page.height.toDouble()/page.width*width).toInt()
                                    val bitmap=Bitmap.createBitmap(width,height,Bitmap.Config.ARGB_8888);bitmap.eraseColor(Color.WHITE)
                                    page.render(bitmap,null,null,PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                                    val stream=ByteArrayOutputStream();bitmap.compress(Bitmap.CompressFormat.PNG,100,stream)
                                    images.add(stream.toByteArray());bitmap.recycle()
                                }
                            }
                        }
                        result.success(images)
                    } finally {file.delete()}
                }
                else -> return false
            }
        } catch(e: Exception) {output=null;reply=null;result.error("FILE_ERROR","Unable to complete file operation",null)}
        return true
    }
    fun onResult(request: Int, code: Int, data: Intent?): Boolean {
        if(request!=101 && request!=102)return false
        val result=reply;reply=null
        try {
            val uri=data?.data
            if(code!=Activity.RESULT_OK || uri==null){result?.success(false);return true}
            if(request==101){
                activity.contentResolver.openInputStream(uri).use { input ->
                    val collected=ByteArrayOutputStream()
                    val buffer=ByteArray(8192)
                    while(true){val n=input!!.read(buffer);if(n<0)break;collected.write(buffer,0,n);if(collected.size()>20*1024*1024)throw IllegalArgumentException("Too large")}
                    val bytes=collected.toByteArray()
                    if(bytes.size>20*1024*1024)throw IllegalArgumentException("Too large")
                    // Only the encrypted file is staged; decryption requires unlock and key.
                    pending.writeBytes(bytes)
                }
            }else{activity.contentResolver.openOutputStream(uri,"wt").use{it!!.write(output!!)}}
            result?.success(true)
        }catch(e:Exception){result?.error("FILE_ERROR","Unable to read or save file",null)}
        finally{output=null}
        return true
    }
}
