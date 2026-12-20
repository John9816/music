package com.music.player

import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.WindowManager
import android.view.WindowManager.LayoutParams as WindowParams
import android.widget.ImageButton
import android.widget.LinearLayout
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodChannel
import kotlin.math.abs
import kotlin.math.roundToInt

// Owned by the audio engine so leaving the Activity does not remove the lyrics.
class FloatingLyricsPlugin : FlutterPlugin {
    private lateinit var channel: MethodChannel
    private var overlay: LyricsWindow? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val app = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "com.music.player/floating_lyrics")
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "granted" -> return@setMethodCallHandler result.success(
                        Build.VERSION.SDK_INT < 23 || Settings.canDrawOverlays(app))
                    "authorize" -> {
                        val intent = Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                            Uri.parse("package:${app.packageName}"))
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        try { app.startActivity(intent) } catch (_: Exception) {
                            intent.data = null
                            app.startActivity(intent)
                        }
                    }
                    "reset" -> {
                        app.getSharedPreferences(PREFS, 0).edit().remove("y").apply()
                        overlay?.moveTo(0.68f)
                    }
                    "hide" -> hide()
                    "render" -> {
                        val window = overlay ?: LyricsWindow(app, channel).also { overlay = it }
                        window.render(call.arguments as Map<*, *>)
                    }
                    else -> return@setMethodCallHandler result.notImplemented()
                }
                result.success(null)
            } catch (e: Exception) {
                hide()
                result.error("overlay", e.message, null)
            }
        }
        channel.invokeMethod("ready", null)
    }

    private fun hide() {
        overlay?.remove()
        overlay = null
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        hide()
    }
}

private const val PREFS = "floating_lyrics_position"

@Suppress("DEPRECATION")
private class LyricsWindow(val app: Context, val channel: MethodChannel) {
    private val manager = app.getSystemService(Context.WINDOW_SERVICE) as WindowManager
    private val prefs = app.getSharedPreferences(PREFS, 0)
    private val metrics get() = app.resources.displayMetrics
    private fun dp(n: Int) = (n * metrics.density).roundToInt()
    private val params = WindowParams(
        WindowParams.MATCH_PARENT, WindowParams.WRAP_CONTENT,
        if (Build.VERSION.SDK_INT >= 26) WindowParams.TYPE_APPLICATION_OVERLAY else WindowParams.TYPE_PHONE,
        WindowParams.FLAG_NOT_FOCUSABLE, PixelFormat.TRANSLUCENT
    ).apply { gravity = Gravity.TOP or Gravity.CENTER_HORIZONTAL }
    private val panel = GradientDrawable().apply { cornerRadius = dp(14).toFloat() }
    private val root = LinearLayout(app).apply {
        orientation = LinearLayout.VERTICAL
        gravity = Gravity.CENTER_HORIZONTAL
        setPadding(dp(12), dp(8), dp(12), dp(8))
        background = panel
    }
    private val lyrics = LyricsCanvas(app)
    private val controls = LinearLayout(app).apply {
        gravity = Gravity.CENTER
        visibility = View.GONE
        background = GradientDrawable().apply {
            cornerRadius = dp(22).toFloat()
            setColor(0xb0202020.toInt())
        }
    }
    private val collapse = Runnable { controls.visibility = View.GONE }
    private var fraction = prefs.getFloat("y", 0.68f)
    private var attached = false
    private var playing = false
    private val playButton: ImageButton
    private val travel get() = (metrics.heightPixels - root.height - dp(48)).coerceAtLeast(1)

    init {
        root.addView(lyrics, WindowParams.MATCH_PARENT, WindowParams.WRAP_CONTENT)
        root.addView(controls, WindowParams.WRAP_CONTENT, WindowParams.WRAP_CONTENT)
        fun button(icon: Int, label: String, method: String): ImageButton {
            val button = ImageButton(app).apply {
                setBackgroundColor(Color.TRANSPARENT)
                setImageResource(icon)
                setColorFilter(Color.WHITE)
                contentDescription = label
                setOnClickListener {
                    scheduleCollapse()
                    channel.invokeMethod(method, null)
                }
            }
            controls.addView(button, dp(48), dp(44))
            return button
        }
        button(android.R.drawable.ic_media_previous, "上一首", "previous")
        playButton = button(android.R.drawable.ic_media_play, "播放", "toggle")
        button(android.R.drawable.ic_media_next, "下一首", "next")
        button(android.R.drawable.ic_lock_lock, "锁定歌词", "lock")
        button(android.R.drawable.ic_menu_close_clear_cancel, "隐藏歌词", "hide")
        root.addOnLayoutChangeListener { _, _, _, _, _, _, _, _, _ -> moveTo(fraction) }
        root.setOnClickListener {
            controls.visibility = if (controls.visibility == View.VISIBLE) View.GONE else View.VISIBLE
            scheduleCollapse()
        }
        var downY = 0f
        var origin = 0
        var dragging = false
        val slop = ViewConfiguration.get(app).scaledTouchSlop
        root.setOnTouchListener { view, event ->
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    downY = event.rawY
                    origin = params.y
                    dragging = false
                    root.removeCallbacks(collapse)
                }
                MotionEvent.ACTION_MOVE -> {
                    val delta = event.rawY - downY
                    if (abs(delta) > slop) dragging = true
                    if (dragging) moveTo((origin + delta) / travel)
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    if (dragging) prefs.edit().putFloat("y", fraction).apply()
                    else if (event.actionMasked == MotionEvent.ACTION_UP) view.performClick()
                    scheduleCollapse()
                }
            }
            true
        }
    }

    private fun scheduleCollapse() {
        root.removeCallbacks(collapse)
        if (controls.visibility == View.VISIBLE) root.postDelayed(collapse, 5000)
    }

    fun moveTo(value: Float) {
        fraction = value.coerceIn(0f, 1f)
        val y = (travel * fraction).roundToInt()
        if (params.y == y) return
        params.y = y
        if (attached) runCatching { manager.updateViewLayout(root, params) }
    }

    fun render(data: Map<*, *>) {
        val locked = data["locked"] == true
        if (locked) controls.visibility = View.GONE
        val flags = WindowParams.FLAG_NOT_FOCUSABLE or (if (locked) WindowParams.FLAG_NOT_TOUCHABLE else 0)
        val changed = params.flags != flags
        params.flags = flags
        // Android 12+ limits opacity of pass-through overlay windows.
        params.alpha = if (locked && Build.VERSION.SDK_INT >= 31) 0.78f else 1f
        if (playing != data["playing"]) {
            playing = data["playing"] == true
            playButton.setImageResource(if (playing) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play)
            playButton.contentDescription = if (playing) "暂停" else "播放"
        }
        val night = (app.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
        val white = when (data["theme"]) { 1 -> true; 2 -> false; else -> night }
        val shade = if (white) 0 else 255
        panel.setColor(Color.argb((data["strength"] as Int) * 255 / 100, shade, shade, shade))
        lyrics.update(data, white)
        if (!attached) {
            moveTo(fraction)
            manager.addView(root, params)
            attached = true
        } else if (changed) manager.updateViewLayout(root, params)
    }

    fun remove() {
        root.removeCallbacks(collapse)
        if (attached) {
            attached = false
            runCatching { manager.removeViewImmediate(root) }
        }
    }
}

private class LyricsCanvas(context: Context) : View(context) {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { isFakeBoldText = true }
    private var text = ""
    private var second = ""
    private var size = 0f
    private var align = 1
    private var progress = 0f

    fun update(data: Map<*, *>, white: Boolean) {
        val font = (data["size"] as Int) * resources.displayMetrics.density
        val translation = data["second"] as String
        if (size != font || second.isEmpty() != translation.isEmpty()) requestLayout()
        size = font
        text = data["text"] as String
        second = translation
        align = data["align"] as Int
        progress = (data["progress"] as Number).toFloat()
        paint.color = if (white) Color.WHITE else Color.BLACK
        paint.setShadowLayer(4f, 0f, 1f, if (white) Color.BLACK else Color.WHITE)
        invalidate()
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        setMeasuredDimension(MeasureSpec.getSize(widthMeasureSpec),
            (size * (if (second.isEmpty()) 1.55f else 2.65f)).roundToInt())
    }

    override fun onDraw(canvas: Canvas) {
        drawLine(canvas, text, size, size * 0.77f)
        if (second.isNotEmpty()) drawLine(canvas, second, size * 0.76f, size * 2.05f)
    }

    private fun drawLine(canvas: Canvas, line: String, font: Float, center: Float) {
        paint.textSize = font
        val full = paint.measureText(line)
        if (full > width) paint.textSize = font * (width / full).coerceAtLeast(0.72f)
        val remaining = width - paint.measureText(line)
        val x = if (remaining < 0) remaining * ((progress - 0.1f) / 0.8f).coerceIn(0f, 1f)
            else remaining * align / 2f
        canvas.drawText(line, x, center - (paint.ascent() + paint.descent()) / 2f, paint)
    }
}
