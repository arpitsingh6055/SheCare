package app.avela.avela

import android.app.*
import android.content.*
import android.os.Build
import java.util.Calendar

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val prefs = context.getSharedPreferences("reminder", Context.MODE_PRIVATE)
        if (!prefs.getBoolean("enabled", false)) return
        if (intent.action != Intent.ACTION_BOOT_COMPLETED && intent.action != Intent.ACTION_TIME_CHANGED && intent.action != Intent.ACTION_TIMEZONE_CHANGED) {
            val manager = context.getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(NotificationChannel("avela_checkin", "Private reminders", NotificationManager.IMPORTANCE_DEFAULT))
            val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
            val pending = PendingIntent.getActivity(context, 0, launch, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            val notification = Notification.Builder(context, "avela_checkin")
                .setSmallIcon(android.R.drawable.ic_menu_today).setContentTitle("A moment for yourself")
                .setContentText("Your private check-in is ready.").setContentIntent(pending)
                .setVisibility(Notification.VISIBILITY_SECRET).setAutoCancel(true).build()
            if (Build.VERSION.SDK_INT < 33 || context.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) == android.content.pm.PackageManager.PERMISSION_GRANTED) manager.notify(41, notification)
        }
        schedule(context)
    }
    companion object {
        fun schedule(context: Context) {
            val prefs = context.getSharedPreferences("reminder", Context.MODE_PRIVATE)
            val pending = PendingIntent.getBroadcast(context, 41, Intent(context, ReminderReceiver::class.java), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            val alarms = context.getSystemService(AlarmManager::class.java)
            alarms.cancel(pending)
            if (!prefs.getBoolean("enabled", false)) return
            val whenNext = Calendar.getInstance().apply {
                set(Calendar.HOUR_OF_DAY, prefs.getInt("hour", 20)); set(Calendar.MINUTE, prefs.getInt("minute", 0)); set(Calendar.SECOND, 0)
                if (timeInMillis <= System.currentTimeMillis()) add(Calendar.DATE, 1)
            }
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, whenNext.timeInMillis, pending)
        }
    }
}
