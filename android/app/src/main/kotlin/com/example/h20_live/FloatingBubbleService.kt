package com.example.h20_live

import android.animation.ValueAnimator
import android.app.Service
import android.content.Intent
import android.content.res.Configuration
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
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.view.WindowInsets
import android.view.WindowManager
import android.view.animation.DecelerateInterpolator
import android.view.animation.OvershootInterpolator
import android.widget.FrameLayout
import android.widget.ImageView
import kotlin.math.abs
import kotlin.math.hypot

class FloatingBubbleService : Service() {
    private var windowManager: WindowManager? = null
    private var bubbleView: View? = null
    private var dismissContainer: FrameLayout? = null
    private var dismissIconView: ImageView? = null
    private var insetsWatcherView: View? = null
    private var snapAnimator: ValueAnimator? = null
    private var isHiddenByFullscreen = false
    private var isDragging = false

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M && !Settings.canDrawOverlays(this)) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (bubbleView == null) {
            setupFullscreenWatcher()
            setupDismissTarget()
            showBubble()
        }
        return START_NOT_STICKY
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        // Al rotar pantalla (ej. video horizontal), oculta si estamos en fullscreen o reajusta bordes.
        val bubble = bubbleView ?: return
        val wm = windowManager ?: return
        val params = bubble.layoutParams as? WindowManager.LayoutParams ?: return
        val metrics = resources.displayMetrics
        val density = metrics.density
        val sizePx = (56 * density).toInt()
        val marginPx = (10 * density).toInt()
        val topMinY = (48 * density).toInt()
        val snapBottomMaxY = (metrics.heightPixels - sizePx - (64 * density).toInt())
            .coerceAtLeast(topMinY)

        params.x = if (params.x + sizePx / 2 < metrics.widthPixels / 2) {
            marginPx
        } else {
            metrics.widthPixels - sizePx - marginPx
        }
        params.y = params.y.coerceIn(topMinY, snapBottomMaxY)
        try {
            wm.updateViewLayout(bubble, params)
        } catch (_: Exception) {}
    }

    private fun overlayWindowType(): Int {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION")
            WindowManager.LayoutParams.TYPE_PHONE
        }
    }

    /// Observador nativo de `WindowInsets` del sistema operativo:
    /// detecta automáticamente cuando otra app (ej. video/foto sin detalles en WhatsApp,
    /// YouTube o pantalla completa) oculta la barra de estado y oculta la burbuja sin
    /// necesidad de permisos invasivos ni polling.
    private fun setupFullscreenWatcher() {
        val wm = getSystemService(WINDOW_SERVICE) as WindowManager
        windowManager = wm

        val watcher = View(this).apply {
            setBackgroundColor(Color.TRANSPARENT)
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            watcher.setOnApplyWindowInsetsListener { _, insets ->
                val statusVisible = insets.isVisible(WindowInsets.Type.statusBars())
                setHiddenForFullscreen(!statusVisible)
                insets
            }
        } else {
            @Suppress("DEPRECATION")
            watcher.setOnApplyWindowInsetsListener { _, insets ->
                val shouldHide = insets.systemWindowInsetTop == 0
                setHiddenForFullscreen(shouldHide)
                insets
            }
        }

        val watcherParams = WindowManager.LayoutParams(
            1,
            WindowManager.LayoutParams.MATCH_PARENT,
            overlayWindowType(),
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                fitInsetsTypes = 0
            }
        }

        insetsWatcherView = watcher
        try {
            wm.addView(watcher, watcherParams)
        } catch (_: Exception) {
            insetsWatcherView = null
        }
    }

    private fun setHiddenForFullscreen(hide: Boolean) {
        if (isHiddenByFullscreen == hide) return
        isHiddenByFullscreen = hide
        val bubble = bubbleView ?: return
        if (hide && !isDragging) {
            bubble.animate().cancel()
            bubble.animate()
                .alpha(0f)
                .scaleX(0.75f)
                .scaleY(0.75f)
                .setDuration(150)
                .withEndAction {
                    if (isHiddenByFullscreen) {
                        bubble.visibility = View.GONE
                    }
                }
                .start()
        } else if (!hide) {
            bubble.animate().cancel()
            bubble.visibility = View.VISIBLE
            bubble.animate()
                .alpha(1f)
                .scaleX(1f)
                .scaleY(1f)
                .setDuration(180)
                .start()
        }
    }

    /// Genera el ícono circular de la papelera inferior (normal o activo en rojo).
    private fun createDismissBitmap(sizePx: Int, density: Float, active: Boolean): Bitmap {
        val output = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(output)
        val center = sizePx / 2f
        val radius = center - 2f * density

        val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = if (active) Color.parseColor("#E6DC2626") else Color.parseColor("#CC111827")
            style = Paint.Style.FILL
        }
        canvas.drawCircle(center, center, radius, bgPaint)

        val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = if (active) Color.WHITE else Color.parseColor("#B3FFFFFF")
            style = Paint.Style.STROKE
            strokeWidth = 2f * density
        }
        canvas.drawCircle(center, center, radius, strokePaint)

        // Dibuja un ícono limpio de papelera (tapa + cuerpo + líneas).
        val iconPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.WHITE
            style = Paint.Style.STROKE
            strokeWidth = 2.1f * density
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
        }
        val w = sizePx * 0.28f
        val topY = center - sizePx * 0.14f
        val bottomY = center + sizePx * 0.18f

        // Tapa y asa superior
        canvas.drawLine(center - w * 0.72f, topY, center + w * 0.72f, topY, iconPaint)
        canvas.drawLine(
            center - w * 0.28f,
            topY - 3.5f * density,
            center + w * 0.28f,
            topY - 3.5f * density,
            iconPaint
        )
        // Cuerpo del cubo
        val bodyLeft = center - w * 0.55f
        val bodyRight = center + w * 0.55f
        val bodyTop = topY + 2f * density
        canvas.drawLine(bodyLeft, bodyTop, bodyLeft + 2f * density, bottomY, iconPaint)
        canvas.drawLine(bodyRight, bodyTop, bodyRight - 2f * density, bottomY, iconPaint)
        canvas.drawLine(bodyLeft + 2f * density, bottomY, bodyRight - 2f * density, bottomY, iconPaint)
        // Dos líneas verticales interiores
        canvas.drawLine(
            center - w * 0.18f,
            bodyTop + 3.5f * density,
            center - w * 0.14f,
            bottomY - 3.5f * density,
            iconPaint
        )
        canvas.drawLine(
            center + w * 0.18f,
            bodyTop + 3.5f * density,
            center + w * 0.14f,
            bottomY - 3.5f * density,
            iconPaint
        )

        return output
    }

    private fun setupDismissTarget() {
        val wm = getSystemService(WINDOW_SERVICE) as WindowManager
        windowManager = wm

        val density = resources.displayMetrics.density
        val sizePx = (62 * density).toInt()
        val bottomMarginPx = (36 * density).toInt()

        val container = FrameLayout(this).apply {
            setBackgroundColor(Color.TRANSPARENT)
            visibility = View.GONE
            alpha = 0f
            translationY = 48 * density
        }
        val icon = ImageView(this).apply {
            setImageBitmap(createDismissBitmap(sizePx, density, active = false))
            setBackgroundColor(Color.TRANSPARENT)
            scaleType = ImageView.ScaleType.FIT_CENTER
        }
        container.addView(
            icon,
            FrameLayout.LayoutParams(sizePx, sizePx, Gravity.CENTER)
        )

        val params = WindowManager.LayoutParams(
            (84 * density).toInt(),
            (84 * density).toInt(),
            overlayWindowType(),
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL
            y = bottomMarginPx
        }

        dismissContainer = container
        dismissIconView = icon
        try {
            wm.addView(container, params)
        } catch (_: Exception) {
            dismissContainer = null
            dismissIconView = null
        }
    }

    private fun showDismissTarget() {
        val container = dismissContainer ?: return
        val density = resources.displayMetrics.density
        container.animate().cancel()
        container.visibility = View.VISIBLE
        container.alpha = 0f
        container.translationY = 48 * density
        container.animate()
            .alpha(1f)
            .translationY(0f)
            .setDuration(180)
            .setInterpolator(DecelerateInterpolator())
            .start()
    }

    private fun hideDismissTarget() {
        val container = dismissContainer ?: return
        val density = resources.displayMetrics.density
        container.animate().cancel()
        container.animate()
            .alpha(0f)
            .translationY(48 * density)
            .setDuration(150)
            .withEndAction {
                container.visibility = View.GONE
            }
            .start()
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
        val sizePx = (56 * density).toInt()
        val dismissSizePx = (62 * density).toInt()
        val marginPx = (10 * density).toInt()
        val topMinY = (48 * density).toInt()
        val snapBottomMaxY = (metrics.heightPixels - sizePx - (64 * density).toInt())
            .coerceAtLeast(topMinY)

        val circularBitmap = createCircularBubbleBitmap(sizePx, density)
        val dismissNormalBmp = createDismissBitmap(dismissSizePx, density, active = false)
        val dismissActiveBmp = createDismissBitmap(dismissSizePx, density, active = true)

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

        val params = WindowManager.LayoutParams(
            sizePx,
            sizePx,
            overlayWindowType(),
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            x = metrics.widthPixels - sizePx - marginPx
            y = (220 * density).toInt().coerceIn(topMinY, snapBottomMaxY)
        }

        var initialX = 0
        var initialY = 0
        var initialTouchX = 0f
        var initialTouchY = 0f
        val clickSlop = (10 * density).toInt()
        val magnetRadius = 74f * density
        var dismissVisible = false
        var inDismissZone = false

        val dismissLoc = IntArray(2)
        val bubbleLoc = IntArray(2)

        container.setOnTouchListener { view, event ->
            val currentMetrics = resources.displayMetrics
            val screenWidth = currentMetrics.widthPixels
            val screenHeight = currentMetrics.heightPixels
            val dragBottomMaxY = (screenHeight - sizePx - (12 * density).toInt()).coerceAtLeast(topMinY)
            val currentSnapBottom = (screenHeight - sizePx - (64 * density).toInt()).coerceAtLeast(topMinY)

            // Coordenadas reales en pantalla de la papelera (evita desfases por barra de estado/navegación).
            val dismissTarget = dismissContainer
            val dismissCenterX: Float
            val dismissCenterY: Float
            if (dismissTarget != null && dismissTarget.width > 0 && dismissTarget.height > 0) {
                dismissTarget.getLocationOnScreen(dismissLoc)
                dismissCenterX = dismissLoc[0] + dismissTarget.width / 2f
                dismissCenterY = dismissLoc[1] + dismissTarget.height / 2f
            } else {
                dismissCenterX = screenWidth / 2f
                dismissCenterY = screenHeight - (36 + 42) * density
            }

            when (event.action) {
                MotionEvent.ACTION_DOWN -> {
                    snapAnimator?.cancel()
                    isDragging = false
                    dismissVisible = false
                    inDismissZone = false
                    iconView.animate().scaleX(0.92f).scaleY(0.92f).setDuration(80).start()
                    initialX = params.x
                    initialY = params.y
                    initialTouchX = event.rawX
                    initialTouchY = event.rawY
                    true
                }
                MotionEvent.ACTION_MOVE -> {
                    val deltaX = event.rawX - initialTouchX
                    val deltaY = event.rawY - initialTouchY
                    if (!dismissVisible && (abs(deltaX) > clickSlop || abs(deltaY) > clickSlop)) {
                        isDragging = true
                        dismissVisible = true
                        showDismissTarget()
                    }

                    val rawNextX = initialX + deltaX.toInt()
                    val rawNextY = (initialY + deltaY.toInt()).coerceIn(topMinY, dragBottomMaxY)

                    // Usa las coordenadas reales en pantalla del dedo / burbuja para comparar con la papelera.
                    view.getLocationOnScreen(bubbleLoc)
                    val offsetX = bubbleLoc[0] - params.x
                    val offsetY = bubbleLoc[1] - params.y
                    val bubbleScreenCenterX = rawNextX + offsetX + sizePx / 2f
                    val bubbleScreenCenterY = rawNextY + offsetY + sizePx / 2f
                    val distToDismiss = hypot(
                        bubbleScreenCenterX - dismissCenterX,
                        bubbleScreenCenterY - dismissCenterY
                    )
                    val nowInZone = dismissVisible && distToDismiss <= magnetRadius

                    if (nowInZone != inDismissZone) {
                        inDismissZone = nowInZone
                        dismissIconView?.setImageBitmap(
                            if (inDismissZone) dismissActiveBmp else dismissNormalBmp
                        )
                        dismissIconView?.animate()
                            ?.scaleX(if (inDismissZone) 1.18f else 1f)
                            ?.scaleY(if (inDismissZone) 1.18f else 1f)
                            ?.setDuration(120)
                            ?.start()
                        if (inDismissZone) {
                            view.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                        }
                    }

                    if (inDismissZone) {
                        // Centra exactamente la burbuja encima del círculo de la papelera.
                        params.x = (dismissCenterX - offsetX - sizePx / 2f).toInt()
                        params.y = (dismissCenterY - offsetY - sizePx / 2f).toInt()
                    } else {
                        params.x = rawNextX
                        params.y = rawNextY
                    }

                    try {
                        wm.updateViewLayout(container, params)
                    } catch (_: Exception) {}
                    true
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    isDragging = false
                    iconView.animate().scaleX(1f).scaleY(1f).setDuration(120).start()
                    val dx = abs(event.rawX - initialTouchX)
                    val dy = abs(event.rawY - initialTouchY)

                    if (event.action == MotionEvent.ACTION_UP && inDismissZone) {
                        // Soltada sobre la papelera: ambos hacen exactamente la misma animación
                        // sincronizada (deslizan hacia abajo y se desvanecen juntos).
                        val dropDistance = 56 * density
                        val interpolator = DecelerateInterpolator()
                        dismissContainer?.animate()?.cancel()
                        dismissContainer?.animate()
                            ?.translationY(dropDistance)
                            ?.scaleX(0.75f)
                            ?.scaleY(0.75f)
                            ?.alpha(0f)
                            ?.setDuration(170)
                            ?.setInterpolator(interpolator)
                            ?.start()
                        container.animate().cancel()
                        container.animate()
                            .translationY(dropDistance)
                            .scaleX(0.75f)
                            .scaleY(0.75f)
                            .alpha(0f)
                            .setDuration(170)
                            .setInterpolator(interpolator)
                            .withEndAction { stopSelf() }
                            .start()
                        return@setOnTouchListener true
                    }

                    if (dismissVisible) {
                        dismissIconView?.setImageBitmap(dismissNormalBmp)
                        dismissIconView?.scaleX = 1f
                        dismissIconView?.scaleY = 1f
                        hideDismissTarget()
                    }

                    if (event.action == MotionEvent.ACTION_UP && dx < clickSlop && dy < clickSlop) {
                        openAppAtPos()
                    } else {
                        val centerX = params.x + sizePx / 2
                        val targetX = if (centerX < screenWidth / 2) {
                            marginPx
                        } else {
                            screenWidth - sizePx - marginPx
                        }
                        val targetY = params.y.coerceIn(topMinY, currentSnapBottom)
                        val startX = params.x
                        val startY = params.y
                        snapAnimator?.cancel()
                        snapAnimator = ValueAnimator.ofFloat(0f, 1f).apply {
                            duration = 280
                            interpolator = OvershootInterpolator(0.75f)
                            addUpdateListener { anim ->
                                val t = anim.animatedValue as Float
                                params.x = (startX + (targetX - startX) * t).toInt()
                                params.y = (startY + (targetY - startY) * t).toInt()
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
        dismissContainer?.let { view ->
            try {
                windowManager?.removeView(view)
            } catch (_: Exception) {}
        }
        dismissContainer = null
        dismissIconView = null
        insetsWatcherView?.let { view ->
            try {
                windowManager?.removeView(view)
            } catch (_: Exception) {}
        }
        insetsWatcherView = null
    }
}
