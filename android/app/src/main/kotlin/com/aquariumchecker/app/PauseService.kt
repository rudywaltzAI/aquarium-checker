package com.aquariumchecker.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

/**
 * Keeps the app running while a filter is paused, so it can switch the
 * filter off again before the filter restarts by itself and turn it back on
 * when the pause ends, or while the user wants the filters watched in the
 * background. Shows an ongoing notification meanwhile.
 *
 * The Dart side does the work; this service only keeps the process, the CPU
 * and Wi-Fi awake. If it stops anyway, the filters restart by themselves.
 */
class PauseService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val notification = notification(
            this,
            intent?.getStringExtra(EXTRA_TITLE) ?: "Aquarium Checker",
            intent?.getStringExtra(EXTRA_TEXT) ?: "",
            intent?.getBooleanExtra(EXTRA_WATCHING, false) ?: false,
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
        running = true
        instance = this
        acquireLocks()
        // If Android kills the app, the Dart side is gone too: do not restart.
        return START_NOT_STICKY
    }

    // WIFI_MODE_FULL_HIGH_PERF is deprecated, but it is the mode that keeps
    // Wi-Fi from sleeping while the screen is off.
    @Suppress("DEPRECATION")
    private fun acquireLocks() {
        val lock = wakeLock ?: getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "AquariumChecker:filterPause")
            .apply { setReferenceCounted(false) }
            .also { wakeLock = it }
        // Lapses after a day unless renewed: the Dart side calls show() at
        // least twice a day while it runs.
        lock.acquire(25 * 60 * 60 * 1000L)
        if (wifiLock == null) {
            val wifi = applicationContext.getSystemService(WifiManager::class.java)
            wifiLock = wifi.createWifiLock(
                WifiManager.WIFI_MODE_FULL_HIGH_PERF,
                "AquariumChecker:filterPause",
            ).apply {
                setReferenceCounted(false)
                acquire()
            }
        }
    }

    override fun onDestroy() {
        running = false
        instance = null
        wakeLock?.takeIf { it.isHeld }?.release()
        wifiLock?.takeIf { it.isHeld }?.release()
        wakeLock = null
        wifiLock = null
        super.onDestroy()
    }

    companion object {
        private const val CHANNEL_ID = "filter_pause"
        private const val NOTIFICATION_ID = 4702
        private const val EXTRA_TITLE = "title"
        private const val EXTRA_TEXT = "text"
        private const val EXTRA_WATCHING = "watching"

        @Volatile
        private var running = false

        @Volatile
        private var instance: PauseService? = null

        /**
         * Starts the service, or updates its notification and renews its
         * locks if it runs.
         */
        fun show(context: Context, title: String, text: String, watching: Boolean) {
            createChannel(context)
            if (running) {
                context.getSystemService(NotificationManager::class.java)
                    .notify(NOTIFICATION_ID, notification(context, title, text, watching))
                instance?.acquireLocks()
                return
            }
            val intent = Intent(context, PauseService::class.java)
                .putExtra(EXTRA_TITLE, title)
                .putExtra(EXTRA_TEXT, text)
                .putExtra(EXTRA_WATCHING, watching)
            context.startForegroundService(intent)
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, PauseService::class.java))
        }

        private fun createChannel(context: Context) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Running in the background",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "Shown while Aquarium Checker keeps a filter " +
                    "paused or watches your filters"
            }
            context.getSystemService(NotificationManager::class.java)
                .createNotificationChannel(channel)
        }

        private fun notification(
            context: Context,
            title: String,
            text: String,
            watching: Boolean,
        ): Notification {
            val open = PendingIntent.getActivity(
                context,
                0,
                Intent(context, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            return Notification.Builder(context, CHANNEL_ID)
                .setSmallIcon(
                    if (watching) {
                        android.R.drawable.ic_menu_view
                    } else {
                        android.R.drawable.ic_media_pause
                    },
                )
                .setContentTitle(title)
                .setContentText(text)
                .setContentIntent(open)
                .setOngoing(true)
                .setCategory(Notification.CATEGORY_SERVICE)
                .build()
        }
    }
}
