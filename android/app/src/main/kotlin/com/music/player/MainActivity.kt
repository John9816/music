package com.music.player

import android.Manifest
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.PackageInfo
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.core.content.FileProvider
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest

class MainActivity : AudioServiceActivity() {
    private var pendingApkPath: String? = null
    private var pendingInstallResult: MethodChannel.Result? = null
    private var pendingNotificationPermissionResult: MethodChannel.Result? = null
    private var audioSpectrumBridge: AudioSpectrumBridge? = null
    private var deviceMusicBridge: DeviceMusicBridge? = null
    private var recognitionBridge: RecognitionCaptureBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        DailyRecommendationReceiver.register(this, flutterEngine)
        val connectivity = applicationContext.getSystemService(android.net.ConnectivityManager::class.java)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "duckmusic/downloads")
            .setMethodCallHandler { call, result ->
                if (call.method == "isWifi") {
                    val caps = connectivity.getNetworkCapabilities(connectivity.activeNetwork)
                    result.success(caps?.hasTransport(android.net.NetworkCapabilities.TRANSPORT_WIFI) == true)
                } else result.notImplemented()
            }
        if (!flutterEngine.plugins.has(FloatingLyricsPlugin::class.java)) {
            flutterEngine.plugins.add(FloatingLyricsPlugin())
        }
        if (!flutterEngine.plugins.has(SessionEqualizerPlugin::class.java)) {
            flutterEngine.plugins.add(SessionEqualizerPlugin())
        }
        // Draw edge-to-edge so Flutter's SystemUiMode.edgeToEdge takes effect and
        // MediaQuery padding accurately reports status bar / gesture / cutout insets.
        // Without this the window still fits system bars, which hides content behind
        // the notch on punch-hole devices. Flutter's AnnotatedRegion paints the bars.
        WindowCompat.setDecorFitsSystemWindows(window, false)
        audioSpectrumBridge?.dispose()
        audioSpectrumBridge = AudioSpectrumBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        deviceMusicBridge?.dispose()
        deviceMusicBridge = DeviceMusicBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        recognitionBridge?.dispose()
        recognitionBridge = RecognitionCaptureBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        // 统一的设备家族探测，供各厂商特性共用（只读，无副作用）。
        DeviceProfileBridge.register(flutterEngine, this)
        // vivo 原子岛（notification.superx.*）本地发送通道。
        OriginIslandBridge.register(flutterEngine, this)
        // 一加三段式拨杆：只监听标准铃音模式广播。
        AlertSliderBridge.register(flutterEngine, this)
        // 节日图标切换（activity-alias 启停）。
        AppIconBridge.register(flutterEngine, this)
        val legacyAuthStore = LegacyAuthSessionStore.fromContext(applicationContext)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, LEGACY_AUTH_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "readLegacyAuthSession" -> result.success(legacyAuthStore.read()?.toMap())
                    "clearLegacyAuthSession" -> {
                        legacyAuthStore.clear()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UPDATE_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "getAppIdentity") {
                    val info = packageManager.getPackageInfo(packageName, 0)
                    result.success(mapOf(
                        "packageName" to packageName,
                        "version" to info.versionName,
                        "buildNumber" to versionCode(info),
                        "production" to (packageName == "com.music.player"),
                    ))
                    return@setMethodCallHandler
                }
                if (call.method != "installApk") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val path = call.argument<String>("path")
                if (path.isNullOrBlank() || !File(path).isFile) {
                    result.error("INVALID_APK", "安装包不存在，请重新下载", null)
                    return@setMethodCallHandler
                }
                val rejection = validateUpdate(path)
                if (rejection != null) {
                    result.error(rejection.code, rejection.message, null)
                    return@setMethodCallHandler
                }
                if (pendingInstallResult != null) {
                    result.error("INSTALL_PENDING", "请先完成当前安装授权", null)
                    return@setMethodCallHandler
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                    !packageManager.canRequestPackageInstalls()
                ) {
                    pendingApkPath = path
                    pendingInstallResult = result
                    try { startActivity(
                        Intent(
                            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                            Uri.parse("package:$packageName"),
                        ),
                    ) } catch (_: Exception) {
                        pendingInstallResult = null
                        pendingApkPath = null
                        result.error("INSTALL_PERMISSION", "无法打开安装授权页面", null)
                    }
                    return@setMethodCallHandler
                }
                result.success(openPackageInstaller(path))
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CAST_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "startCast" -> result.success(
                        mapOf(
                            "supported" to false,
                            "connected" to false,
                            "message" to "Android 暂未配置 Google Cast 接收端，请使用外部播放页投屏",
                        ),
                    )
                    "stopCast" -> result.success(null)
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, INSETS_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getSafeAreaTop" -> result.success(safeAreaTopDp())
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, NOTIFICATION_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestPermission" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
                            PackageManager.PERMISSION_GRANTED
                        ) {
                            if (pendingNotificationPermissionResult != null) {
                                result.error("REQUEST_IN_PROGRESS", "通知权限请求正在处理中", null)
                                return@setMethodCallHandler
                            }
                            pendingNotificationPermissionResult = result
                            requestPermissions(
                                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                NOTIFICATION_PERMISSION_REQUEST_CODE,
                            )
                        } else {
                            result.success(true)
                        }
                    }
                    "areNotificationsEnabled" -> {
                        val enabled = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                            getSystemService(NotificationManager::class.java)
                                .areNotificationsEnabled()
                        } else {
                            true
                        }
                        result.success(enabled)
                    }
                    "openNotificationSettings" -> {
                        try {
                            startActivity(
                                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                                    putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                },
                            )
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (recognitionBridge?.permission(requestCode) == true) return
        if (deviceMusicBridge?.onRequestPermissionsResult(requestCode) == true) return
        if (audioSpectrumBridge?.onRequestPermissionsResult(requestCode) == true) return
        if (requestCode != NOTIFICATION_PERMISSION_REQUEST_CODE) return
        val granted = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
        pendingNotificationPermissionResult?.success(granted)
        pendingNotificationPermissionResult = null
    }

    @Deprecated("Android requires this callback for the projection consent result")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        recognitionBridge?.result(requestCode, resultCode, data)
    }

    override fun onDestroy() {
        recognitionBridge?.dispose()
        recognitionBridge = null
        pendingInstallResult?.error("INSTALL_INTERRUPTED", "安装已中断，请重新检查更新", null)
        pendingInstallResult = null
        pendingApkPath = null
        audioSpectrumBridge?.dispose()
        audioSpectrumBridge = null
        deviceMusicBridge?.dispose()
        deviceMusicBridge = null
        // 权限弹窗期间 Activity 可能被系统回收，此时 onRequestPermissionsResult
        // 不会再触发。若不在这里兜底回调，Dart 侧的 await 会永久挂起，
        // 导致通知权限再也不会被请求第二次。
        pendingNotificationPermissionResult?.let { result ->
            val granted = Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
                checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
            try {
                result.success(granted)
            } catch (_: Exception) {
                // 引擎可能已断开，忽略即可。
            }
        }
        pendingNotificationPermissionResult = null
        super.onDestroy()
    }

    override fun onResume() {
        super.onResume()
        audioSpectrumBridge?.onResume()
        val path = pendingApkPath ?: return
        val result = pendingInstallResult
        pendingApkPath = null
        pendingInstallResult = null
        val rejection = validateUpdate(path)
        if (rejection != null) {
            result?.error(rejection.code, rejection.message, null)
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            packageManager.canRequestPackageInstalls()
        ) {
            result?.success(openPackageInstaller(path))
        } else {
            result?.error("INSTALL_PERMISSION", "未允许安装应用，可重新检查更新后授权", null)
        }
    }

    override fun onPause() {
        audioSpectrumBridge?.onPause()
        super.onPause()
    }

    override fun onStop() {
        audioSpectrumBridge?.onStop()
        super.onStop()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        recognitionBridge?.dispose()
        recognitionBridge = null
        audioSpectrumBridge?.dispose()
        audioSpectrumBridge = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    /**
     * 顶部安全区高度（dp）：取系统栏与屏幕挖孔两者的较大值。
     *
     * 背景：targetSdk 已进入 Android 15+ 的强制 edge-to-edge 区间，窗口必然铺满整屏，
     * 内容避让完全依赖 insets。部分国产 ROM 不会把 displayCutout 的 inset 透传给
     * Flutter，MediaQuery.padding.top 只剩下状态栏高度，居中标题就会被屏幕正中的
     * 挖孔压住。这里直接向系统要一份，交给 Dart 侧在缺失时兜底。
     */
    private fun safeAreaTopDp(): Int {
        val insets = ViewCompat.getRootWindowInsets(window.decorView) ?: return 0
        val bars = insets.getInsets(WindowInsetsCompat.Type.systemBars()).top
        val cutout = insets.getInsets(WindowInsetsCompat.Type.displayCutout()).top
        val density = resources.displayMetrics.density.takeIf { it > 0f } ?: 1f
        return Math.round(maxOf(bars, cutout) / density)
    }

    private fun openPackageInstaller(path: String): Boolean {
        return try {
            if (validateUpdate(path) != null) return false
            val file = File(path)
            val uri = FileProvider.getUriForFile(
                this,
                "$packageName.update_file_provider",
                file,
            )
            startActivity(
                Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(uri, "application/vnd.android.package-archive")
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                },
            )
            true
        } catch (_: Exception) {
            false
        }
    }

    @Suppress("DEPRECATION")
    private fun versionCode(info: PackageInfo): Long =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) info.longVersionCode else info.versionCode.toLong()

    @Suppress("DEPRECATION")
    private fun apkIdentity(info: PackageInfo): InstalledApk {
        val signatures = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.signingInfo?.apkContentsSigners
        } else { info.signatures }
        val hashes = signatures.orEmpty().map { signature ->
            MessageDigest.getInstance("SHA-256").digest(signature.toByteArray())
                .joinToString("") { "%02x".format(it) }
        }.toSet()
        return InstalledApk(info.packageName, versionCode(info), hashes)
    }

    @Suppress("DEPRECATION")
    private fun validateUpdate(path: String): UpdateRejection? = try {
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P)
            PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
        val archive = packageManager.getPackageArchiveInfo(path, flags)
        if (archive == null) UpdateRejection("INVALID_APK", "安装包无法解析，请重新下载")
        else ApkUpdatePolicy.rejection(
            apkIdentity(packageManager.getPackageInfo(packageName, flags)), apkIdentity(archive)
        )
    } catch (_: Exception) {
        UpdateRejection("INVALID_APK", "安装包校验失败，请重新下载")
    }

    companion object {
        private const val UPDATE_CHANNEL = "duckmusic/update"
        private const val INSETS_CHANNEL = "com.music.player/insets"
        private const val CAST_CHANNEL = "com.751152.duckmusic/cast"
        private const val NOTIFICATION_CHANNEL =
            "com.751152.duckmusic/notifications"
        private const val NOTIFICATION_PERMISSION_REQUEST_CODE = 7511
        private const val LEGACY_AUTH_CHANNEL = "duckmusic/legacy_auth_session"
    }
}
