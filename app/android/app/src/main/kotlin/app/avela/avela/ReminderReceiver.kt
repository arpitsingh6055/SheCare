package app.avela.avela

import android.app.*
import android.content.*
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar

/**
 * Local reminders. Flutter sends the whole plan (local dates, a time of day and
 * the notification text); this class schedules one alarm per event plus an
 * optional daily check-in, and reschedules after reboot, clock or time-zone
 * changes. Times are resolved in the device's current time zone each time, so
 * travel and daylight-saving changes keep the intended local time.
 */
class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED -> {
                schedule(context); return
            }
        }
        val title = intent.getStringExtra("title") ?: NEUTRAL_TITLE
        val text = intent.getStringExtra("text") ?: NEUTRAL_TEXT
        val id = intent.getIntExtra("id", DAILY_ID)
        notify(context, id, title, text)
        schedule(context)
    }

    companion object {
        const val DAILY_ID = 41
        const val EVENT_BASE = 100
        const val MAX_EVENTS = 8
        const val NEUTRAL_TITLE = "A gentle reminder"
        const val NEUTRAL_TEXT = "Tap to open."
        private const val PREFS = "reminder"

        fun save(context: Context, hour: Int, minute: Int, daily: Boolean, dailyTitle: String, dailyText: String, events: List<Map<String, String>>) {
            val arr = JSONArray()
            events.take(MAX_EVENTS).forEach { arr.put(JSONObject(it)) }
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putInt("hour", hour).putInt("minute", minute)
                .putBoolean("enabled", daily)
                .putString("dailyTitle", dailyTitle).putString("dailyText", dailyText)
                .putString("events", arr.toString())
                .apply()
        }

        fun clear(context: Context) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().clear().apply()
            schedule(context)
        }

        private fun pending(context: Context, id: Int, title: String, text: String): PendingIntent =
            PendingIntent.getBroadcast(
                context, id,
                Intent(context, ReminderReceiver::class.java).putExtra("id", id).putExtra("title", title).putExtra("text", text),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )

        fun schedule(context: Context) {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val alarms = context.getSystemService(AlarmManager::class.java)
            val hour = prefs.getInt("hour", 9)
            val minute = prefs.getInt("minute", 0)
            // Cancel everything first so removed events do not fire.
            alarms.cancel(pending(context, DAILY_ID, "", ""))
            for (i in 0 until MAX_EVENTS) alarms.cancel(pending(context, EVENT_BASE + i, "", ""))

            if (prefs.getBoolean("enabled", false)) {
                val next = Calendar.getInstance().apply {
                    set(Calendar.HOUR_OF_DAY, hour); set(Calendar.MINUTE, minute); set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0)
                    if (timeInMillis <= System.currentTimeMillis()) add(Calendar.DATE, 1)
                }
                alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next.timeInMillis,
                    pending(context, DAILY_ID, prefs.getString("dailyTitle", NEUTRAL_TITLE)!!, prefs.getString("dailyText", NEUTRAL_TEXT)!!))
            }
            val events = try { JSONArray(prefs.getString("events", "[]")) } catch (e: Exception) { JSONArray() }
            for (i in 0 until minOf(events.length(), MAX_EVENTS)) {
                val e = events.getJSONObject(i)
                val parts = e.optString("date").split("-").mapNotNull { it.toIntOrNull() }
                if (parts.size != 3) continue
                val at = Calendar.getInstance().apply {
                    clear(); set(parts[0], parts[1] - 1, parts[2], hour, minute, 0)
                }
                if (at.timeInMillis <= System.currentTimeMillis()) continue
                alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at.timeInMillis,
                    pending(context, EVENT_BASE + i, e.optString("title", NEUTRAL_TITLE), e.optString("text", NEUTRAL_TEXT)))
            }
        }

        fun notify(context: Context, id: Int, title: String, text: String) {
            if (Build.VERSION.SDK_INT >= 33 &&
                context.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED) return
            val manager = context.getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(NotificationChannel("avela_checkin", "Reminders", NotificationManager.IMPORTANCE_DEFAULT))
            val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
            val open = PendingIntent.getActivity(context, 0, launch, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            // The lock-screen version always uses neutral text, whatever the
            // chosen wording.
            val public = Notification.Builder(context, "avela_checkin")
                .setSmallIcon(android.R.drawable.ic_menu_today)
                .setContentTitle(NEUTRAL_TITLE).setContentText(NEUTRAL_TEXT).build()
            val notification = Notification.Builder(context, "avela_checkin")
                .setSmallIcon(android.R.drawable.ic_menu_today)
                .setContentTitle(title).setContentText(text)
                .setStyle(Notification.BigTextStyle().bigText(text))
                .setContentIntent(open)
                .setVisibility(Notification.VISIBILITY_PRIVATE)
                .setPublicVersion(public)
                .setAutoCancel(true).build()
            manager.notify(id, notification)
        }
    }
}
