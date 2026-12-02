package com.example.h20_live

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "h2o_live/floating_bubble"
        private const val NOTIF_CHANNEL = "h2o_live/notifications"
        private const val TANK_ALERT_CHANNEL_ID = "h2o_tank_alerts"
        private const val TANK_ALERT_NOTIF_ID = 2001
        private const val REQ_POST_NOTIFICATIONS = 4012
    }

    private var bubbleChannel: MethodChannel? = null
    private var isActivityForeground: Boolean = false

    override fun onResume() {
        super.onResume()
        isActivityForeground = true
        // Garantiza que la burbuja nunca permanezca visible mientras la app está abierta
        stopService(Intent(this, FloatingBubbleService::class.java))
    }

    override fun onPause() {
        isActivityForeground = false
        super.onPause()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        bubbleChannel = channel

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "hasPermission" -> {
                    val granted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        Settings.canDrawOverlays(this)
                    } else {
                        true
                    }
                    result.success(granted)
                }
                "requestPermission" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(this)) {
                        val intent = Intent(
                            Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                            Uri.parse("package:$packageName")
                        ).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                    }
                    result.success(true)
                }
                "showBubble" -> {
                    if (isActivityForeground) {
                        result.success(false)
                        return@setMethodCallHandler
                    }
                    val granted = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        Settings.canDrawOverlays(this)
                    } else {
                        true
                    }
                    if (granted) {
                        startService(Intent(this, FloatingBubbleService::class.java))
                    }
                    result.success(granted)
                }
                "hideBubble" -> {
                    stopService(Intent(this, FloatingBubbleService::class.java))
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, NOTIF_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestNotificationPermission" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
                            PackageManager.PERMISSION_GRANTED
                        ) {
                            requestPermissions(
                                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                REQ_POST_NOTIFICATIONS
                            )
                        }
                        result.success(true)
                    }
                    "showTankLowNotification" -> {
                        val percent = call.argument<Int>("percent") ?: 0
                        val liters = call.argument<Int>("liters") ?: 0
                        val threshold = call.argument<Int>("thresholdPercent") ?: 10
                        showFilteredTankLowNotification(percent, liters, threshold)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun showFilteredTankLowNotification(percent: Int, liters: Int, threshold: Int) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return
        }

        val manager = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                TANK_ALERT_CHANNEL_ID,
                "Alertas de tanques",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Avisa cuando el Tanque 2 (Agua Filtrada) entra en nivel de riesgo."
            }
            manager.createNotificationChannel(channel)
        }

        val launchIntent = Intent(this, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        val pendingFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val contentIntent = PendingIntent.getActivity(this, 0, launchIntent, pendingFlags)

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, TANK_ALERT_CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        val notification = builder
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("Agua Filtrada en nivel bajo ($percent%)")
            .setContentText("Quedan ~$liters L (límite ≤ $threshold%). Recuerda filtrar desde Tanque 1.")
            .setStyle(
                Notification.BigTextStyle().bigText(
                    "El Tanque 2 (Agua Filtrada) bajó a $percent% (~$liters L), por debajo del límite de $threshold%. Recuerda filtrar agua desde Tanque 1."
                )
            )
            .setAutoCancel(true)
            .setContentIntent(contentIntent)
            .build()

        manager.notify(TANK_ALERT_NOTIF_ID, notification)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.getBooleanExtra("open_pos", false)) {
            bubbleChannel?.invokeMethod("openPos", null)
        }
    }

    override fun onDestroy() {
        stopService(Intent(this, FloatingBubbleService::class.java))
        super.onDestroy()
    }
}
