package com.aquariumchecker.app

import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendingResult: MethodChannel.Result? = null

    /**
     * One engine for the whole process, kept when the screen is closed, so
     * the app keeps running in the background while [PauseService] holds the
     * process. Reopening the app shows the same, still running app.
     */
    override fun provideFlutterEngine(context: Context): FlutterEngine {
        FlutterEngineCache.getInstance().get(ENGINE_ID)?.let { return it }
        // Registers the plugins too.
        return FlutterEngine(context.applicationContext).also {
            it.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint.createDefault(),
            )
            FlutterEngineCache.getInstance().put(ENGINE_ID, it)
        }
    }

    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "request" -> requestLocalNetwork(result)
                    else -> result.notImplemented()
                }
            }
        // Uses only the application context: works without this activity.
        val appContext = applicationContext
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, BACKGROUND_CHANNEL)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "show" -> {
                            PauseService.show(
                                appContext,
                                call.argument<String>("title") ?: "",
                                call.argument<String>("text") ?: "",
                                call.argument<Boolean>("watching") ?: false,
                            )
                            result.success(null)
                        }
                        "stop" -> {
                            PauseService.stop(appContext)
                            result.success(null)
                        }
                        "alert" -> {
                            FilterAlerts.show(
                                appContext,
                                call.argument<String>("key") ?: "",
                                call.argument<String>("title") ?: "",
                                call.argument<String>("text") ?: "",
                            )
                            result.success(null)
                        }
                        "dismissAlert" -> {
                            FilterAlerts.dismiss(appContext, call.arguments as String)
                            result.success(null)
                        }
                        "requestNotifications" -> {
                            requestNotifications()
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("background", e.message, null)
                }
            }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        // The engine outlives this activity: drop the handler that needs it.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler(null)
        pendingResult?.success(false)
        pendingResult = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    /** Asks to show notifications (Android 13 and later). */
    private fun requestNotifications() {
        if (Build.VERSION.SDK_INT >= 33 &&
            !isFinishing &&
            checkSelfPermission(NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(NOTIFICATIONS), NOTIFICATIONS_REQUEST_CODE)
        }
    }

    /**
     * Android 17 blocks apps that target API 37 from the local network until
     * the user grants ACCESS_LOCAL_NETWORK (shown as "Nearby devices").
     * Older Android versions allow it with the INTERNET permission alone.
     */
    private fun requestLocalNetwork(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 37 ||
            checkSelfPermission(LOCAL_NETWORK) == PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        if (pendingResult != null) {
            result.error("busy", "A permission request is already open", null)
            return
        }
        pendingResult = result
        requestPermissions(arrayOf(LOCAL_NETWORK), REQUEST_CODE)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQUEST_CODE) return
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        pendingResult?.success(granted)
        pendingResult = null
    }

    companion object {
        private const val ENGINE_ID = "main"
        private const val CHANNEL = "aquarium_checker/local_network"
        private const val BACKGROUND_CHANNEL = "aquarium_checker/background"
        private const val NOTIFICATIONS = "android.permission.POST_NOTIFICATIONS"
        private const val NOTIFICATIONS_REQUEST_CODE = 4703
        private const val LOCAL_NETWORK = "android.permission.ACCESS_LOCAL_NETWORK"
        private const val REQUEST_CODE = 4701
    }
}
