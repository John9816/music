package com.music.player

import android.app.*
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.*
import android.media.projection.*
import android.os.*
import androidx.annotation.RequiresApi
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** Audio-only projection. No display, frames, files or recording survive this session. */
@RequiresApi(29)
class RecognitionCaptureService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private var receiver: ResultReceiver? = null
    private var projection: MediaProjection? = null
    @Volatile private var ended = false
    private val projectionCallback = object : MediaProjection.Callback() {
        override fun onStop() = finish(null, "系统音频授权已结束")
    }
    override fun onBind(intent: Intent?) = null

    @Suppress("DEPRECATION")
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == "cancel") {
            finish(null, "已停止设备内识曲")
            return START_NOT_STICKY
        }
        val target = intent?.getParcelableExtra<ResultReceiver>("receiver")
        val consent = intent?.getParcelableExtra<Intent>("consent")
        if (receiver != null || ended) {
            target?.send(Activity.RESULT_CANCELED, Bundle().apply { putString("message", "音频采集正在结束，请重试") })
            return START_NOT_STICKY
        }
        receiver = target
        try {
            val notificationManager = getSystemService(NotificationManager::class.java)
            notificationManager.createNotificationChannel(NotificationChannel("recognition", "设备内识曲", NotificationManager.IMPORTANCE_LOW))
            val cancel = PendingIntent.getService(this, 0, Intent(this, RecognitionCaptureService::class.java).setAction("cancel"),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            val notice = Notification.Builder(this, "recognition")
                .setSmallIcon(android.R.drawable.ic_btn_speak_now).setContentTitle("正在识别设备播放的音乐")
                .setContentText("仅采集约 9 秒音频，点按停止").setOngoing(true).setContentIntent(cancel).build()
            startForeground(4927, notice, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
            requireNotNull(consent)
            val manager = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
            val grant = requireNotNull(manager.getMediaProjection(Activity.RESULT_OK, consent))
            projection = grant
            grant.registerCallback(projectionCallback, handler)
            Thread({ capture(grant) }, "duckmusic-audio-match").start()
        } catch (_: Exception) {
            finish(null, "系统未允许采集当前音频")
        }
        return START_NOT_STICKY
    }

    @Suppress("MissingPermission")
    private fun capture(grant: MediaProjection) {
        var record: AudioRecord? = null
        try {
            val rate = 22050
            val format = AudioFormat.Builder().setSampleRate(rate).setChannelMask(AudioFormat.CHANNEL_IN_MONO)
                .setEncoding(AudioFormat.ENCODING_PCM_16BIT).build()
            val config = AudioPlaybackCaptureConfiguration.Builder(grant)
                .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
                .addMatchingUsage(AudioAttributes.USAGE_GAME)
                .addMatchingUsage(AudioAttributes.USAGE_UNKNOWN).build()
            val min = AudioRecord.getMinBufferSize(rate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
            require(min > 0)
            val audio = AudioRecord.Builder().setAudioFormat(format).setBufferSizeInBytes(maxOf(min * 2, 8192))
                .setAudioPlaybackCaptureConfig(config).build()
            record = audio
            audio.startRecording()
            val pcm = ShortArray(rate * 9)
            var samples = 0
            val deadline = SystemClock.elapsedRealtime() + 12000
            while (!ended && samples < pcm.size && SystemClock.elapsedRealtime() < deadline) {
                val count = audio.read(pcm, samples, minOf(2048, pcm.size - samples), AudioRecord.READ_NON_BLOCKING)
                if (count < 0) error("read")
                samples += count
                if (count == 0) Thread.sleep(10)
            }
            if (ended) return
            if (samples != pcm.size || pcm.none { kotlin.math.abs(it.toInt()) > 16 }) {
                handler.post { finish(null, "没有采集到可用声音，请播放音乐；部分应用不允许采集，可改用麦克风") }
                return
            }
            val size = samples * 2
            val wav = ByteBuffer.allocate(size + 44).order(ByteOrder.LITTLE_ENDIAN)
            wav.put("RIFF".toByteArray()).putInt(size + 36).put("WAVEfmt ".toByteArray()).putInt(16)
                .putShort(1).putShort(1).putInt(rate).putInt(rate * 2).putShort(2).putShort(16)
                .put("data".toByteArray()).putInt(size)
            wav.asShortBuffer().put(pcm)
            handler.post { finish(wav.array(), null) }
        } catch (_: Exception) {
            handler.post { finish(null, "无法读取设备音频，可改用麦克风") }
        } finally {
            try { record?.stop() } catch (_: Exception) {}
            record?.release()
        }
    }

    private fun finish(bytes: ByteArray?, error: String?) {
        if (ended) return
        ended = true
        val grant = projection
        projection = null
        try { grant?.unregisterCallback(projectionCallback) } catch (_: RuntimeException) {}
        try { grant?.stop() } catch (_: RuntimeException) {}
        try {
            receiver?.send(if (bytes == null) Activity.RESULT_CANCELED else Activity.RESULT_OK, Bundle().apply {
                if (bytes != null) putByteArray("audio", bytes) else putString("message", error)
            })
        } finally {
            receiver = null
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
        }
    }
    override fun onDestroy() {
        finish(null, "设备内识曲已结束")
        super.onDestroy()
    }
}
