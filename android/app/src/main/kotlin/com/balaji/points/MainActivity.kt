package com.balaji.points

import android.content.ComponentName
import android.content.pm.PackageManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val iconChannel = "com.balaji.points/app_icon"
    private val defaultLauncher = "DefaultLauncher"
    private val festivalLaunchers = mapOf(
        "aadi_perukku" to "FestivalAadiPerukku",
        "ayudha_pooja" to "FestivalAyudhaPooja",
        "bhogi" to "FestivalBhogi",
        "christmas" to "FestivalChristmas",
        "deepavali" to "FestivalDeepavali",
        "holi" to "FestivalHoli",
        "independence_day" to "FestivalIndependenceDay",
        "kaanum_pongal" to "FestivalKaanumPongal",
        "karthigai_deepam" to "FestivalKarthigaiDeepam",
        "maha_shivaratri" to "FestivalMahaShivaratri",
        "mattu_pongal" to "FestivalMattuPongal",
        "navaratri" to "FestivalNavaratri",
        "new_year" to "FestivalNewYear",
        "republic_day" to "FestivalRepublicDay",
        "tamil_new_year" to "FestivalTamilNewYear",
        "thai_pongal" to "FestivalThaiPongal",
        "thaipusam" to "FestivalThaipusam",
        "vaikasi_visakam" to "FestivalVaikasiVisakam",
        "vijayadashami" to "FestivalVijayadashami",
        "vinayagar_chaturthi" to "FestivalVinayagarChaturthi",
    )

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, iconChannel)
            .setMethodCallHandler { call, result ->
                if (call.method != "setAppIcon") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }

                val iconKey = call.argument<String>("iconKey")
                if (iconKey != null && iconKey !in festivalLaunchers) {
                    result.error(
                        "invalid_icon",
                        "The requested app icon is not bundled.",
                        null,
                    )
                    return@setMethodCallHandler
                }

                try {
                    setLauncherIcon(iconKey)
                    result.success(null)
                } catch (error: Exception) {
                    result.error("icon_change_failed", error.message, null)
                }
            }
    }

    private fun setLauncherIcon(iconKey: String?) {
        val selectedLauncher = iconKey?.let(festivalLaunchers::get) ?: defaultLauncher
        val launchers = festivalLaunchers.values + defaultLauncher

        for (launcher in launchers) {
            val component = ComponentName(packageName, "$packageName.$launcher")
            val shouldEnable = launcher == selectedLauncher
            val isEnabled = when (packageManager.getComponentEnabledSetting(component)) {
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
                PackageManager.COMPONENT_ENABLED_STATE_DISABLED -> false
                else -> packageManager.getActivityInfo(component, 0).enabled
            }
            if (isEnabled != shouldEnable) {
                packageManager.setComponentEnabledSetting(
                    component,
                    if (shouldEnable) {
                        PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                    } else {
                        PackageManager.COMPONENT_ENABLED_STATE_DISABLED
                    },
                    PackageManager.DONT_KILL_APP,
                )
            }
        }
    }
}