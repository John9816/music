package com.music.player

import android.app.*
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Calendar

class DailyRecommendationReceiver : BroadcastReceiver() {
    companion object {
        private const val CHANNEL = "daily_recommendation"
        private const val REMIND = "com.music.player.DAILY_RECOMMENDATION"
        private const val ID = 6101
        private fun prefs(c: Context) = c.getSharedPreferences(CHANNEL, Context.MODE_PRIVATE)
        private fun enabled(c: Context) = prefs(c).getBoolean("enabled", false)
        private fun schedule(c: Context, active: Boolean) {
            val manager = c.getSystemService(AlarmManager::class.java)
            val alarm = PendingIntent.getBroadcast(c, ID,
                Intent(c, DailyRecommendationReceiver::class.java).setAction(REMIND),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            if (!active) {
                manager.cancel(alarm)
                c.getSystemService(NotificationManager::class.java).cancel(ID)
                return
            }
            val next = Calendar.getInstance().apply {
                set(Calendar.HOUR_OF_DAY, 6)
                set(Calendar.MINUTE, 0)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
                if (timeInMillis <= System.currentTimeMillis()) add(Calendar.DAY_OF_YEAR, 1)
            }
            manager.set(AlarmManager.RTC_WAKEUP, next.timeInMillis, alarm)
        }
        fun register(activity: Activity, engine: FlutterEngine) {
            val c = activity.applicationContext
            MethodChannel(engine.dartExecutor.binaryMessenger, "com.751152.duckmusic/daily")
                .setMethodCallHandler { call, result ->
                    when (call.method) {
                        "get" -> result.success(enabled(c))
                        "set" -> try {
                            val value = call.arguments == true
                            schedule(c, value)
                            prefs(c).edit().putBoolean("enabled", value).apply()
                            result.success(value)
                        } catch (e: SecurityException) {
                            result.error("ALARM_DENIED", "无法设置提醒", null)
                        }
                        else -> result.notImplemented()
                    }
                }
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (!enabled(context)) return
        schedule(context, true)
        if (intent.action != REMIND) return
        val manager = context.getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= 24 && !manager.areNotificationsEnabled()) return
        val open = context.packageManager.getLaunchIntentForPackage(context.packageName) ?: return
        val action = PendingIntent.getActivity(context, ID, open,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val notification = if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel(CHANNEL, "每日推荐", NotificationManager.IMPORTANCE_DEFAULT))
            Notification.Builder(context, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        try {
            manager.notify(ID, notification.setSmallIcon(R.drawable.ic_notification_music)
                .setContentTitle("每日推荐").setContentText("来听听今天的推荐歌曲")
                .setContentIntent(action).setAutoCancel(true).build())
        } catch (_: SecurityException) { /* Permission can change during delivery. */ }
    }
}
