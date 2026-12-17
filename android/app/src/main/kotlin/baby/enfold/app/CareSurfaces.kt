package baby.enfold.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.SystemClock
import android.util.AtomicFile
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import java.io.File

class CareWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        CareSurfaces(context).updateWidgets(manager, ids)
    }
}

@Suppress("DEPRECATION")
class CareSurfaces(private val context: Context) {
    companion object {
        const val CHANNEL = "care_timers"
        const val ACTION = "baby.enfold.app.CARE"
    }

    private val notifications = context.getSystemService(NotificationManager::class.java)
    private val cache = AtomicFile(File(context.noBackupFilesDir, "care-widget.json"))

    fun channelBlocked() = Build.VERSION.SDK_INT >= 26 &&
        notifications.getNotificationChannel(CHANNEL)?.importance == NotificationManager.IMPORTANCE_NONE

    fun allowed() = notifications.areNotificationsEnabled() && !channelBlocked()

    // All changes go through the same Flutter actions as Today. Distinct,
    // immutable intents keep a tap tied to the exact timer the user saw.
    private fun shortcut(command: String): PendingIntent {
        val intent = Intent(context, MainActivity::class.java)
            .setAction(ACTION)
            .putExtra("command", command)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        return PendingIntent.getActivity(context, command.hashCode(), intent, PendingIntent.FLAG_IMMUTABLE)
    }

    fun publish(raw: String) {
        val data = JSONObject(raw)
        if (Build.VERSION.SDK_INT >= 26) {
            notifications.createNotificationChannel(
                NotificationChannel(CHANNEL, data.getString("channel"), NotificationManager.IMPORTANCE_LOW)
                    .apply { setSound(null, null); setShowBadge(false) },
            )
        }
        // A widget can be added while the Flutter engine is stopped.
        if (runCatching { cache.readFully().decodeToString() }.getOrNull() != raw) {
            try {
                val stream = cache.startWrite()
                try {
                    stream.write(raw.toByteArray())
                    cache.finishWrite(stream)
                } catch (_: java.io.IOException) {
                    cache.failWrite(stream)
                }
            } catch (_: java.io.IOException) {
                // Even with no space left, clear any obsolete notification.
                cache.delete()
            }
        }
        val manager = AppWidgetManager.getInstance(context)
        updateWidgets(manager, manager.getAppWidgetIds(ComponentName(context, CareWidget::class.java)), data)
        val timers = data.getJSONArray("timers")
        for ((kind, id) in listOf("sleep" to 7301, "nurse" to 7302)) {
            val timer = (0 until timers.length()).map { timers.getJSONObject(it) }
                .find { it.getString("kind") == kind }
            if (timer == null || !allowed()) {
                notifications.cancel(id)
                continue
            }
            val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, CHANNEL)
                else Notification.Builder(context).setPriority(Notification.PRIORITY_LOW)
            builder.setSmallIcon(R.drawable.ic_stat_enfold)
                .setColor(context.getColor(R.color.notification_sage))
                .setOnlyAlertOnce(true)
                .setOngoing(true)
                .setVisibility(Notification.VISIBILITY_PUBLIC)
                .setContentIntent(shortcut("open"))
                .setContentTitle(timer.getString("title"))
            if (timer.has("base")) {
                builder.setWhen(timer.getLong("base")).setUsesChronometer(true)
                    .setShowWhen(true).setContentText(data.getString("open"))
            } else {
                builder.setShowWhen(false).setContentText(timer.getString("paused"))
            }
            val actions = timer.getJSONArray("actions")
            for (i in 0 until actions.length()) {
                val action = actions.getJSONObject(i)
                builder.addAction(
                    Notification.Action.Builder(null, action.getString("title"), shortcut(action.getString("command")))
                        .apply { if (Build.VERSION.SDK_INT >= 31) setAuthenticationRequired(true) }
                        .build(),
                )
            }
            try {
                notifications.notify(id, builder.build())
            } catch (_: SecurityException) {
                // Permission can be revoked while returning to the app.
                notifications.cancel(id)
            }
        }
    }

    fun updateWidgets(manager: AppWidgetManager, ids: IntArray, snapshot: JSONObject? = null) {
        if (ids.isEmpty()) return
        val data = snapshot ?: runCatching { JSONObject(cache.readFully().decodeToString()) }.getOrDefault(JSONObject())
        val views = RemoteViews(context.packageName, R.layout.care_widget)
        views.setOnClickPendingIntent(R.id.care_root, shortcut("open"))
        for ((id, key) in listOf(
            R.id.care_feed to "feed", R.id.care_diaper to "diaper",
            R.id.care_sleep to "sleep", R.id.care_nurse to "nurse",
        )) {
            if (data.has(key)) views.setTextViewText(id, data.getString(key))
            views.setOnClickPendingIntent(id, shortcut(key))
        }

        val timers = data.optJSONArray("timers")
        val count = timers?.length() ?: 0
        views.setViewVisibility(R.id.care_idle, if (count == 0) View.VISIBLE else View.GONE)
        if (data.has("quick")) views.setTextViewText(R.id.care_idle, "Enfold  ·  " + data.getString("quick"))
        for (i in 0..1) {
            val row = if (i == 0) R.id.care_first else R.id.care_second
            val title = if (i == 0) R.id.care_first_title else R.id.care_second_title
            val clock = if (i == 0) R.id.care_first_clock else R.id.care_second_clock
            val timer = timers?.optJSONObject(i)
            views.setViewVisibility(row, if (timer == null) View.GONE else View.VISIBLE)
            if (timer == null) continue
            val running = timer.has("base")
            views.setTextViewText(title, if (running) timer.getString("title")
                else timer.getString("title") + " · " + timer.getString("paused"))
            views.setViewVisibility(clock, if (running) View.VISIBLE else View.GONE)
            if (running) {
                val elapsed = (System.currentTimeMillis() - timer.getLong("base")).coerceAtLeast(0)
                views.setChronometer(clock, SystemClock.elapsedRealtime() - elapsed, null, true)
            }
        }
        manager.updateAppWidget(ids, views)
    }
}
