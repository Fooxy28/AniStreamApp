package com.anistream.anistream_app

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import kotlin.math.roundToInt

class MainActivity : FlutterActivity() {
    companion object {
        private const val PLAYER_CONTROLS_CHANNEL = "com.anistream.anistream_app/player_controls"
        private const val BACKGROUND_DOWNLOAD_CHANNEL =
            "com.anistream.anistream_app/background_download"
        private const val BACKGROUND_DOWNLOAD_EVENTS_CHANNEL =
            "com.anistream.anistream_app/background_download_events"
        private const val REQ_POST_NOTIFICATIONS = 1001
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, PLAYER_CONTROLS_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getBrightness" -> {
                        val lp = window.attributes
                        val current = if (lp.screenBrightness >= 0f) {
                            lp.screenBrightness.toDouble()
                        } else {
                            try {
                                Settings.System.getInt(
                                    contentResolver,
                                    Settings.System.SCREEN_BRIGHTNESS,
                                ) / 255.0
                            } catch (_: Exception) {
                                0.5
                            }
                        }
                        result.success(current.coerceIn(0.0, 1.0))
                    }

                    "setBrightness" -> {
                        val value = call.argument<Double>("value") ?: 0.5
                        val clamped = value.coerceIn(0.01, 1.0)
                        val lp = window.attributes
                        lp.screenBrightness = clamped.toFloat()
                        window.attributes = lp
                        result.success(null)
                    }

                    "resetBrightness" -> {
                        val lp = window.attributes
                        lp.screenBrightness = WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                        window.attributes = lp
                        result.success(null)
                    }

                    "getVolume" -> {
                        val audioManager =
                            getSystemService(Context.AUDIO_SERVICE) as AudioManager
                        val current = audioManager.getStreamVolume(AudioManager.STREAM_MUSIC)
                        val max = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                        val ratio = if (max > 0) current.toDouble() / max.toDouble() else 0.5
                        result.success(ratio.coerceIn(0.0, 1.0))
                    }

                    "setVolume" -> {
                        val value = call.argument<Double>("value") ?: 0.5
                        val clamped = value.coerceIn(0.0, 1.0)
                        val audioManager =
                            getSystemService(Context.AUDIO_SERVICE) as AudioManager
                        val max = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                        if (max > 0) {
                            val target = (clamped * max).roundToInt().coerceIn(0, max)
                            audioManager.setStreamVolume(AudioManager.STREAM_MUSIC, target, 0)
                        }
                        result.success(null)
                    }

                    "setKeepScreenOn" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        if (enabled) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                        result.success(null)
                    }

                    "isOnline" -> {
                        val cm =
                            getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
                        val network = cm.activeNetwork
                        val caps = if (network != null) cm.getNetworkCapabilities(network) else null
                        val online = caps != null &&
                            caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
                            caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
                        result.success(online)
                    }

                    "isWifi" -> {
                        val cm =
                            getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
                        val network = cm.activeNetwork
                        val caps = if (network != null) cm.getNetworkCapabilities(network) else null
                        val wifi = caps != null &&
                            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
                        result.success(wifi)
                    }

                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, BACKGROUND_DOWNLOAD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestNotificationPermission" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
                            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
                            PackageManager.PERMISSION_GRANTED
                        ) {
                            requestPermissions(
                                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                REQ_POST_NOTIFICATIONS,
                            )
                        }
                        result.success(null)
                    }

                    "enqueueTask" -> {
                        val episodeId = call.argument<String>("episodeId").orEmpty()
                        val animeTitle = call.argument<String>("animeTitle").orEmpty()
                        val episodeLabel = call.argument<String>("episodeLabel").orEmpty()
                        val resolution = call.argument<String>("resolution").orEmpty()
                        val localFilePath = call.argument<String>("localFilePath").orEmpty()
                        val urls = call.argument<List<String>>("urls").orEmpty()
                            .filter { it.isNotBlank() }
                        val userAgent = call.argument<String>("userAgent").orEmpty()

                        if (episodeId.isEmpty() || localFilePath.isEmpty() || urls.isEmpty()) {
                            result.success(false)
                        } else {
                            DownloadForegroundService.enqueue(
                                context = applicationContext,
                                episodeId = episodeId,
                                animeTitle = animeTitle,
                                episodeLabel = episodeLabel,
                                resolution = resolution,
                                localFilePath = localFilePath,
                                urls = urls,
                                userAgent = userAgent,
                            )
                            result.success(true)
                        }
                    }

                    "cancelTask" -> {
                        val episodeId = call.argument<String>("episodeId").orEmpty()
                        if (episodeId.isNotEmpty()) {
                            DownloadForegroundService.cancelTask(episodeId)
                        }
                        result.success(null)
                    }

                    "cancelAll" -> {
                        DownloadForegroundService.cancelAll()
                        result.success(null)
                    }

                    "getTasks" -> {
                        result.success(DownloadForegroundService.getTaskSnapshots())
                    }

                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, BACKGROUND_DOWNLOAD_EVENTS_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    DownloadForegroundService.eventListener = { payload ->
                        events?.success(payload)
                    }
                }

                override fun onCancel(arguments: Any?) {
                    DownloadForegroundService.eventListener = null
                }
            })
    }
}
