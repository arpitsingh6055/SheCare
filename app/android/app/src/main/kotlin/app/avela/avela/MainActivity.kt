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
                "schedule" -> {
                    @Suppress("UNCHECKED_CAST")
                    val events = (call.argument<List<Map<String, String>>>("events") ?: emptyList())
                    ReminderReceiver.save(this, call.argument<Int>("hour") ?: 9, call.argument<Int>("minute") ?: 0,
                        call.argument<Boolean>("daily") ?: false,
                        call.argument<String>("dailyTitle") ?: ReminderReceiver.NEUTRAL_TITLE,
                        call.argument<String>("dailyText") ?: ReminderReceiver.NEUTRAL_TEXT, events)
                    ReminderReceiver.schedule(this)
                    result.success(null)
                }
                "notificationPermission" -> {
                    if (android.os.Build.VERSION.SDK_INT >= 33 &&
                        checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
                        requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 41)
                        result.success(false)
                    } else result.success(true)
                }
                "reminder" -> {
                    // Legacy call used when deleting all data: clear every reminder.
                    ReminderReceiver.clear(this)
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
