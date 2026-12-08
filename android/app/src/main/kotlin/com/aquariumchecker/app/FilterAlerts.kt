package com.aquariumchecker.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent

/** Alert notifications, such as a fault a filter reports. */
object FilterAlerts {
    private const val CHANNEL_ID = "filter_alerts"
    private const val TAG = "filter_alert"

    fun show(context: Context, key: String, title: String, text: String) {
        val manager = context.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID,
                "Filter alerts",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "Faults your filters report, such as a stuck rotor"
            },
        )
        val open = PendingIntent.getActivity(
            context,
            0,
            Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val notification = Notification.Builder(context, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_warning)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(text))
            .setContentIntent(open)
            .setAutoCancel(true)
            .setCategory(Notification.CATEGORY_ERROR)
            .build()
        // Without the notification permission this shows nothing.
        try {
            manager.notify(TAG, key.hashCode(), notification)
        } catch (e: SecurityException) {
            // Notifications not allowed: the filter page still shows the fault.
        }
    }

    fun dismiss(context: Context, key: String) {
        context.getSystemService(NotificationManager::class.java)
            .cancel(TAG, key.hashCode())
    }
}
