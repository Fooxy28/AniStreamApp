package com.anistream.anistream_app

import android.content.Context
import android.media.AudioManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.math.roundToInt

class MainActivity : FlutterActivity() {
    companion object {
        private const val PLAYER_CONTROLS_CHANNEL = "com.anistream.anistream_app/player_controls"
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
    }
}
