package com.modu.reader

import android.app.Activity
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

class LauncherModu : IconLauncher()

// Disabling an alias can finish the activity it launched. The persistent reader
// runs in its own task under MainActivity, never under a switchable component.
open class IconLauncher : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        startActivity(Intent(this, MainActivity::class.java).apply {
            action = Intent.ACTION_MAIN
            addCategory(Intent.CATEGORY_LAUNCHER)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
            intent.extras?.let { putExtras(it) }
        })
        finish()
    }
}

object AppIcon {
    private val icons = listOf("modu", "green", "ocean", "purple", "ink", "sunset", "pink")

    fun register(context: Context, messenger: BinaryMessenger) {
        MethodChannel(messenger, "com.modu.reader/app_icon").setMethodCallHandler { call, result ->
            if (call.method != "set") {
                result.notImplemented()
            } else {
                try {
                    setLauncher(context, call.arguments as String)
                    result.success(null)
                } catch (e: RuntimeException) {
                    result.error("app_icon", e.message, null)
                }
            }
        }
    }

    private fun setLauncher(context: Context, icon: String) {
        require(icon in icons)
        val pm = context.packageManager
        val changes = icons.mapNotNull { name ->
            val component = ComponentName(context, "com.modu.reader.Launcher" + name.replaceFirstChar { it.uppercase() })
            val enabled = when (pm.getComponentEnabledSetting(component)) {
                PackageManager.COMPONENT_ENABLED_STATE_DEFAULT -> name == "modu"
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
                else -> false
            }
            val selected = name == icon
            if (enabled == selected) null else component to if (selected)
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED else PackageManager.COMPONENT_ENABLED_STATE_DISABLED
        }
        if (changes.isEmpty()) return
        val flags = PackageManager.DONT_KILL_APP
        if (Build.VERSION.SDK_INT >= 33) {
            pm.setComponentEnabledSettings(changes.map { (component, state) ->
                PackageManager.ComponentEnabledSetting(component, state, flags)
            })
        } else {
            // Earlier Android versions have no batch API. Always keep an entry enabled.
            changes.sortedBy { it.second != PackageManager.COMPONENT_ENABLED_STATE_ENABLED }
                .forEach { (component, state) -> pm.setComponentEnabledSetting(component, state, flags) }
        }
    }
}
