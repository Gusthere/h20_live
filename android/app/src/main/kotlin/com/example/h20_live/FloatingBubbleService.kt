package com.example.h20_live

import android.animation.ValueAnimator
import android.app.Service
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.Shader
import android.os.Build
import android.os.IBinder
import android.provider.Settings
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.view.animation.OvershootInterpolator
import android.widget.FrameLayout
import android.widget.ImageView
import kotlin.math.abs

class FloatingBubbleService : Service() {
    private var windowManager: WindowManager? = null
    private var bubbleView: View? = null
    private var snapAnimator: ValueAnimator? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(this)) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (bubbleView == null) {
            showBubble()
        }
        return START_NOT_STICKY
    }

    /// Genera un Bitmap circular real con canal alfa transparente, anillo blanco y borde azul.
    /// Al estar recortado en el propio Bitmap, nunca pierde la forma circular al tocar o animar.
    private fun createCircularBubbleBitmap(sizePx: Int, density: Float): Bitmap {
        val output = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(output)
        val center = sizePx / 2f
        val outerStroke = 2f * density
        val whiteRing = 2.5f * density

        // Fondo circular blanco + borde azul exterior
        val outerRadius = center - outerStroke / 2f
        val whitePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            style = Paint.Style.FILL
        }
        canvas.drawCircle(center, center, outerRadius, whitePaint)

        // Ícono recortado en círculo interior usando BitmapShader
        val iconRadius = (center - outerStroke - whiteRing).coerceAtLeast(1f)
        val srcBitmap = BitmapFactory.decodeResource(resources, R.mipmap.ic_launcher)
        if (srcBitmap != null) {
            val shader = BitmapShader(srcBitmap, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
            val diameter = iconRadius * 2f
            val scale = maxOf(
                diameter / srcBitmap.width.toFloat(),
                diameter / srcBitmap.height.toFloat()
            )
            val dx = center - (srcBitmap.width * scale) / 2f
            val dy = center - (srcBitmap.height * scale) / 2f
            val matrix = Matrix().apply {
                setScale(scale, scale)
                postTranslate(dx, dy)
            }
            shader.setLocalMatrix(matrix)

            val iconPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply {
                this.shader = shader
            }
            canvas.drawCircle(center, center, iconRadius, iconPaint)
        }

        // Borde azul nítido alrededor del círculo
        val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.parseColor("#0284C7")
            style = Paint.Style.STROKE
            strokeWidth = outerStroke
        }
        canvas.drawCircle(center, center, outerRadius, borderPaint)

        return output
    }

    private fun showBubble() {
        val wm = getSystemService(WINDOW_SERVICE) as WindowManager
        windowManager = wm

        val metrics = resources.displayMetrics
        val density = metrics.density
        val screenWidth = metrics.widthPixels
        val screenHeight = metrics.heightPixels
        val sizePx = (56 * density).toInt()
        val marginPx = (10 * density).toInt()
        val topMinY = (48 * density).toInt()
        val bottomMaxY = (screenHeight - sizePx - (64 * density).toInt()).coerceAtLeast(topMinY)

        val circularBitmap = createCircularBubbleBitmap(sizePx, density)
        val container = FrameLayout(this).apply {
            setBackgroundColor(Color.TRANSPARENT)
        }

        val iconView = ImageView(this).apply {
            setImageBitmap(circularBitmap)
            setBackgroundColor(Color.TRANSPARENT)
            scaleType = ImageView.ScaleType.FIT_CENTER
        }
        container.addView(
            iconView,
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT
            )
        )

        val overlayType = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }

        val params = WindowManager.LayoutParams(
            sizePx,
            sizePx,
            overlayType,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = screenWidth - sizePx - marginPx
            y = (220 * density).toInt().coerceIn(topMinY, bottomMaxY)
        }

        var initialX = 0
        var initialY = 0
        var initialTouchX = 0f
        var initialTouchY = 0f
        val clickSlop = (10 * density).toInt()

        container.setOnTouchListener { _, event ->
            when (event.action) {
                MotionEvent.ACTION_DOWN -> {
                    snapAnimator?.cancel()
                    iconView.animate().scaleX(0.92f).scaleY(0.92f).setDuration(80).start()
                    initialX = params.x
                    initialY = params.y
                    initialTouchX = event.rawX
                    initialTouchY = event.rawY
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val nextX = initialX + (event.rawX - initialTouchX).toInt()
                    val nextY = (initialY + (event.rawY - initialTouchY).toInt())
                        .coerceIn(topMinY, bottomMaxY)
                    params.x = nextX
                    params.y = nextY
                    try {
                        wm.updateViewLayout(container, params)
                    } catch (_: Exception) {}
                    true
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    iconView.animate().scaleX(1f).scaleY(1f).setDuration(120).start()
                    val dx = abs(event.rawX - initialTouchX)
                    val dy = abs(event.rawY - initialTouchY)
                    if (event.action == MotionEvent.ACTION_UP && dx < clickSlop && dy < clickSlop) {
                        openAppAtPos()
                    } else {
                        val centerX = params.x + sizePx / 2
                        val targetX = if (centerX < screenWidth / 2) {
                            marginPx
                        } else {
                            screenWidth - sizePx - marginPx
                        }
                        snapAnimator?.cancel()
                        snapAnimator = ValueAnimator.ofInt(params.x, targetX).apply {
                            duration = 280
                            interpolator = OvershootInterpolator(0.75f)
                            addUpdateListener { anim ->
                                params.x = anim.animatedValue as Int
                                try {
                                    if (bubbleView != null) {
                                        wm.updateViewLayout(container, params)
                                    }
                                } catch (_: Exception) {}
                            }
                            start()
                        }
                    }
                    true
                }
                else -> false
            }
        }

        bubbleView = container
        try {
            wm.addView(container, params)
        } catch (_: Exception) {
            bubbleView = null
            stopSelf()
        }
    }

    private fun openAppAtPos() {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_REORDER_TO_FRONT
            )
            putExtra("open_pos", true)
        }
        startActivity(launchIntent)
        stopSelf()
    }

    override fun onDestroy() {
        snapAnimator?.cancel()
        snapAnimator = null
        super.onDestroy()
        bubbleView?.let { view ->
            try {
                windowManager?.removeView(view)
            } catch (_: Exception) {}
        }
        bubbleView = null
    }
}
