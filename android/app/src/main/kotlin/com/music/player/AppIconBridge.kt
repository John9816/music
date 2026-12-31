package com.music.player

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * 节日图标切换：每个图标是一个指向 MainActivity 的 activity-alias，
 * 通过启停 alias 换桌面图标。切换时先启用目标、再禁用其余，
 * 且全程 DONT_KILL_APP，避免图标在桌面上短暂消失或进程被杀。
 *
 * alias 在 manifest 中的默认状态：MainActivityDefault 启用、其余禁用；
 * 组件状态为 DEFAULT 时即取 manifest 默认值，getIcon 按此还原。
 */
object AppIconBridge {
    private const val CHANNEL = "duckmusic/app_icon"

    // id -> alias 类名后缀，与 Dart AppIconChoice.id 一一对应。
    private val aliases = linkedMapOf(
        "default" to "MainActivityDefault",
        "spring" to "MainActivitySpring",
        "midautumn" to "MainActivityMidAutumn",
        "christmas" to "MainActivityChristmas",
        "newyear" to "MainActivityNewYear",
        "birthday" to "MainActivityBirthday",
        "valentine" to "MainActivityValentine",
        "lantern" to "MainActivityLantern",
        "april" to "MainActivityApril",
        "dragon" to "MainActivityDragon",
        "children" to "MainActivityChildren",
        "qixi" to "MainActivityQixi",
        "national" to "MainActivityNational",
        "halloween" to "MainActivityHalloween",
        "year2027" to "MainActivityYear2027",
    )

    fun register(flutterEngine: FlutterEngine, context: Context) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setIcon" -> {
                        val id = call.arguments as? String
                        result.success(id != null && setIcon(context, id))
                    }
                    "getIcon" -> result.success(currentIcon(context))
                    else -> result.notImplemented()
                }
            }
    }

    private fun component(context: Context, alias: String) =
        ComponentName(context.packageName, "${context.packageName}.$alias")

    private fun isEnabled(context: Context, id: String, alias: String): Boolean {
        val state = context.packageManager
            .getComponentEnabledSetting(component(context, alias))
        return when (state) {
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
            PackageManager.COMPONENT_ENABLED_STATE_DISABLED -> false
            // DEFAULT / DISABLED_USER 等：取 manifest 默认（仅 default 启用）。
            else -> id == "default"
        }
    }

    fun currentIcon(context: Context): String {
        for ((id, alias) in aliases) {
            if (isEnabled(context, id, alias)) return id
        }
        return "default"
    }

    fun setIcon(context: Context, targetId: String): Boolean {
        val targetAlias = aliases[targetId] ?: return false
        val pm = context.packageManager
        return try {
            // 先启用目标，确保任何时刻桌面上至少有一个入口。
            pm.setComponentEnabledSetting(
                component(context, targetAlias),
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                PackageManager.DONT_KILL_APP,
            )
            for ((id, alias) in aliases) {
                if (id == targetId) continue
                pm.setComponentEnabledSetting(
                    component(context, alias),
                    PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                    PackageManager.DONT_KILL_APP,
                )
            }
            true
        } catch (_: Exception) {
            false
        }
    }
}
