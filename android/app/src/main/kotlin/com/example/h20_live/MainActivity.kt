package com.example.h20_live

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "h2o_live/floating_bubble"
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
