package com.music.player

import android.media.audiofx.Equalizer
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.math.roundToInt

/** Bind effects only after just_audio has created a real playback session. */
class SessionEqualizerPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private var channel: MethodChannel? = null
    private var effect: Equalizer? = null
    private var sessionId = 0

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(binding.binaryMessenger, "duckmusic/session_equalizer")
        channel?.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        release()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "parameters" -> {
                    val eq = forSession(call.argument<Int>("sessionId") ?: 0)
                    val range = eq.bandLevelRange
                    result.success(mapOf(
                        "frequencies" to (0 until eq.numberOfBands.toInt()).map {
                            eq.getCenterFreq(it.toShort()) / 1000.0
                        },
                        "minDb" to range[0] / 100.0,
                        "maxDb" to range[1] / 100.0,
                    ))
                }
                "apply" -> {
                    val eq = forSession(call.argument<Int>("sessionId") ?: 0)
                    val gains = call.argument<List<Number>>("gains") ?: emptyList()
                    require(gains.size == eq.numberOfBands.toInt()) { "Band count changed" }
                    require(gains.all { it.toDouble().isFinite() }) { "Invalid gain" }
                    val range = eq.bandLevelRange
                    eq.enabled = false
                    gains.forEachIndexed { index, value ->
                        val millibels = (value.toDouble() * 100).roundToInt()
                            .coerceIn(range[0].toInt(), range[1].toInt())
                        eq.setBandLevel(index.toShort(), millibels.toShort())
                    }
                    eq.enabled = call.argument<Boolean>("enabled") ?: false
                    result.success(null)
                }
                "release" -> {
                    release()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (error: Exception) {
            result.error("EQUALIZER_UNAVAILABLE", error.message, null)
        }
    }

    private fun forSession(id: Int): Equalizer {
        require(id > 0) { "Playback audio session is not ready" }
        if (sessionId != id || effect == null) {
            release()
            val next = Equalizer(0, id)
            effect = next
            sessionId = id
        }
        return requireNotNull(effect)
    }

    private fun release() {
        val old = effect
        effect = null
        sessionId = 0
        try { old?.release() } catch (_: Exception) { }
    }
}
