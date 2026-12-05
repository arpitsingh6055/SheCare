package app.avela.avela

import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.view.WindowManager
import android.os.Bundle

class MainActivity : FlutterFragmentActivity() {
    private lateinit var transfer: TransferBridge
    private var blockScreenshots = true
    override fun onCreate(savedInstanceState: Bundle?) {
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        super.onCreate(savedInstanceState)
        java.io.File(cacheDir,"shared").listFiles()?.forEach { it.delete() }
    }
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        transfer=TransferBridge(this)
        MethodChannel(engine.dartExecutor.binaryMessenger, "app.avela/privacy").setMethodCallHandler { call, result ->
            when (call.method) {
                "disguise" -> {
                    val disguised=call.arguments as? Boolean ?: false
                    val pm=packageManager
                    val enable=if(disguised) "PrivateNotes" else "AvelaLauncher"
                    val disable=if(disguised) "AvelaLauncher" else "PrivateNotes"
                    pm.setComponentEnabledSetting(android.content.ComponentName(this,"$packageName.$enable"),android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_ENABLED,android.content.pm.PackageManager.DONT_KILL_APP)
                    pm.setComponentEnabledSetting(android.content.ComponentName(this,"$packageName.$disable"),android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_DISABLED,android.content.pm.PackageManager.DONT_KILL_APP)
                    result.success(null)
                }
                "reminder" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    getSharedPreferences("reminder", MODE_PRIVATE).edit().putBoolean("enabled", enabled)
                        .putInt("hour", call.argument<Int>("hour") ?: 20).putInt("minute", call.argument<Int>("minute") ?: 0).apply()
                    if (enabled && android.os.Build.VERSION.SDK_INT >= 33) requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 41)
                    ReminderReceiver.schedule(this)
                    result.success(null)
                }
                "secure" -> {
                    blockScreenshots = call.arguments as? Boolean ?: true
                    if (blockScreenshots) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    else window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    result.success(null)
                }
                else -> if(!transfer.handle(call,result)) result.notImplemented()
            }
        }
    }
    @Deprecated("Activity result bridge for document picker")
    override fun onActivityResult(requestCode:Int,resultCode:Int,data:android.content.Intent?) {
        if(!transfer.onResult(requestCode,resultCode,data))super.onActivityResult(requestCode,resultCode,data)
    }
    override fun onPause() {
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        super.onPause()
    }
    override fun onUserLeaveHint() {
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        super.onUserLeaveHint()
    }
    override fun onResume() {
        super.onResume()
        if (!blockScreenshots) window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }
}
