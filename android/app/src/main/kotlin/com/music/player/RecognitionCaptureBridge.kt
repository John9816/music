package com.music.player

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.ResultReceiver
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** One consent result belongs to one capture, even after cancellation/retry. */
class RecognitionCaptureBridge(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "duckmusic/recognition")
    private val handler = Handler(Looper.getMainLooper())
    private var pending: MethodChannel.Result? = null
    private var generation = 0
    private var code = 0
    private val timeout = Runnable { fail("TIMEOUT", "设备音频采集超时") }

    init {
        channel.setMethodCallHandler { call, reply ->
            when (call.method) {
                "cancel" -> { fail("CANCELLED", "已取消识别"); reply.success(null) }
                "capture" -> when {
                    Build.VERSION.SDK_INT < 29 -> reply.error("UNSUPPORTED", "设备内识曲需要 Android 10 或更高版本", null)
                    pending != null -> reply.error("BUSY", "已有识曲任务", null)
                    else -> {
                        pending = reply
                        generation++
                        code = 0x4000 + (generation % 0x2000)
                        try {
                            if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
                                consent()
                            } else {
                                activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), code)
                            }
                        } catch (_: Exception) { fail("UNAVAILABLE", "无法申请音频权限") }
                    }
                }
                else -> reply.notImplemented()
            }
        }
    }

    private fun consent() {
        val manager = activity.getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
        activity.startActivityForResult(manager.createScreenCaptureIntent(), code)
    }

    fun permission(request: Int): Boolean {
        if (request != code || pending == null) return false
        if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            fail("DENIED", "未获得系统音频采集权限")
        } else try { consent() } catch (_: Exception) { fail("UNAVAILABLE", "无法打开系统授权页") }
        return true
    }

    fun result(request: Int, resultCode: Int, data: Intent?): Boolean {
        if (pending == null || request != code) return false
        if (resultCode != Activity.RESULT_OK || data == null || Build.VERSION.SDK_INT < 29) {
            fail("DENIED", "已取消系统音频授权")
            return true
        }
        val session = generation
        val receiver = object : ResultReceiver(handler) {
            override fun onReceiveResult(status: Int, bundle: Bundle?) {
                if (session != generation || pending == null) return
                handler.removeCallbacks(timeout)
                val reply = pending ?: return
                pending = null
                if (status == Activity.RESULT_OK) reply.success(bundle?.getByteArray("audio"))
                else reply.error("CAPTURE_FAILED", bundle?.getString("message") ?: "未采集到设备音频", null)
            }
        }
        try {
            activity.startForegroundService(Intent(activity, RecognitionCaptureService::class.java)
                .putExtra("consent", data).putExtra("receiver", receiver))
            handler.postDelayed(timeout, 17000)
        } catch (_: Exception) { fail("UNAVAILABLE", "系统未允许启动音频采集") }
        return true
    }

    private fun fail(reason: String, message: String) {
        handler.removeCallbacks(timeout)
        val reply = pending ?: return
        pending = null
        activity.stopService(Intent(activity, RecognitionCaptureService::class.java))
        reply.error(reason, message, null)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        fail("CANCELLED", "识曲页面已关闭")
    }
}
