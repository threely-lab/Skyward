package com.follow.clash.plugins

import android.annotation.SuppressLint
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.database.ContentObserver
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import androidx.core.net.toUri
import com.follow.clash.common.Components
import com.follow.clash.common.PendingCallback
import com.follow.clash.common.registerReceiverCompat
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

class BatteryPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityAware,
    EventChannel.StreamHandler {

    private lateinit var context: Context

    private lateinit var methodChannel: MethodChannel

    private lateinit var eventChannel: EventChannel

    private var activityBinding: ActivityPluginBinding? = null

    private val pendingRequest = PendingCallback<Unit>()

    private var events: EventChannel.EventSink? = null

    private var lastPublished: Boolean? = null

    private val pendingPages = ArrayDeque<Intent>()

    private var awaitingPrompt = false

    private val activityResultListener =
        PluginRegistry.ActivityResultListener { requestCode, _, _ ->
            if (requestCode != REQUEST_CODE) {
                return@ActivityResultListener false
            }
            val activity = activityBinding?.activity
            if (awaitingPrompt) {
                awaitingPrompt = false
                // On Xiaomi the prompt only adds the app to the doze allowlist; the
                // PowerKeeper page still has to record "No restrictions". Continue
                // there once the exemption was granted.
                if (activity != null && !isIgnoringOptimizations() && isExemptFromDoze() &&
                    launchNext(activity)
                ) {
                    return@ActivityResultListener true
                }
            }
            pendingPages.clear()
            resolve()
            true
        }

    private val allowlistReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            publish()
        }
    }

    private val saverObserver = object : ContentObserver(Handler(Looper.getMainLooper())) {
        override fun onChange(selfChange: Boolean) {
            publish()
        }
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        methodChannel = MethodChannel(binding.binaryMessenger, "${Components.PACKAGE_NAME}/battery")
        methodChannel.setMethodCallHandler(this)
        eventChannel = EventChannel(
            binding.binaryMessenger,
            "${Components.PACKAGE_NAME}/battery/optimization",
        )
        eventChannel.setStreamHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
        onCancel(null)
        resolve()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "requestIgnoreOptimizations" -> requestIgnoreOptimizations { result.success(null) }
            else -> result.notImplemented()
        }
    }

    override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
        val ignoring = isIgnoringOptimizations()
        sink.success(ignoring)
        context.registerReceiverCompat(
            allowlistReceiver,
            IntentFilter(ACTION_POWER_SAVE_WHITELIST_CHANGED),
        )
        context.contentResolver.registerContentObserver(
            Settings.System.getUriFor(MILLET_NO_RESTRICT_APP),
            false,
            saverObserver,
        )
        events = sink
        lastPublished = ignoring
    }

    override fun onCancel(arguments: Any?) {
        events ?: return
        events = null
        context.unregisterReceiver(allowlistReceiver)
        context.contentResolver.unregisterContentObserver(saverObserver)
    }

    private fun publish() {
        val sink = events ?: return
        val ignoring = isIgnoringOptimizations()
        if (ignoring == lastPublished) {
            return
        }
        lastPublished = ignoring
        sink.success(ignoring)
    }

    private fun resolve() {
        publish()
        pendingRequest.resolve(Unit)
    }

    private fun requestIgnoreOptimizations(callback: (Unit) -> Unit) {
        val activity = activityBinding?.activity
        if (activity == null || isIgnoringOptimizations()) {
            callback(Unit)
            return
        }
        pendingRequest.replace(callback, supersededValue = Unit)
        awaitingPrompt = false
        pendingPages.clear()
        pendingPages.addAll(if (isXiaomi) saverPages() else optimizationPages())
        if (!launchNext(activity)) {
            resolve()
        }
    }

    private fun launchNext(activity: Activity): Boolean {
        while (pendingPages.isNotEmpty()) {
            val page = pendingPages.removeFirst()
            if (launch(activity, page)) {
                awaitingPrompt = page.component?.className == REQUEST_IGNORE_ACTIVITY
                return true
            }
        }
        return false
    }

    @SuppressLint("BatteryLife")
    private fun ignorePrompt(): Intent {
        // VPN continuity is the user-requested core function, so the direct exemption is intentional.
        // Xiaomi publishes a higher-priority handler for the implicit action that opens the
        // MIUI battery detail page instead of the exemption dialog, so target the AOSP dialog
        // explicitly; it only adds the app to the doze allowlist, which is what keeps
        // PowerKeeper from reverting "No restrictions".
        return Intent(
            Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
            "package:${context.packageName}".toUri(),
        ).setComponent(ComponentName(SETTINGS_PACKAGE, REQUEST_IGNORE_ACTIVITY))
    }

    private fun implicitPrompt(): Intent = Intent(
        Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
        "package:${context.packageName}".toUri(),
    )

    private fun optimizationPages(): List<Intent> {
        // Some ROMs drop the direct prompt; the allowlist page still lets the user exempt the app.
        return listOf(
            ignorePrompt(),
            implicitPrompt(),
            Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS),
        )
    }

    private fun saverPages(): List<Intent> {
        // PowerKeeper reverts "No restrictions" back to smart control whenever the app is
        // missing from the doze allowlist. Ask for the system exemption first so the
        // PowerKeeper choice sticks.
        val pages = mutableListOf<Intent>()
        if (!isExemptFromDoze()) {
            pages.add(ignorePrompt())
        }
        val policy = Intent()
            .setComponent(ComponentName(POWERKEEPER_PACKAGE, POWERKEEPER_POLICY_ACTIVITY))
            .putExtra("package_name", context.packageName)
            .putExtra(
                "package_label",
                context.applicationInfo.loadLabel(context.packageManager).toString(),
            )
        val details = Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            "package:${context.packageName}".toUri(),
        )
        pages.add(policy)
        pages.add(implicitPrompt())
        pages.add(details)
        return pages
    }

    private fun launch(activity: Activity, page: Intent): Boolean = try {
        @Suppress("DEPRECATION")
        activity.startActivityForResult(page, REQUEST_CODE)
        true
    } catch (_: ActivityNotFoundException) {
        false
    } catch (_: SecurityException) {
        false
    }

    private fun isExemptFromDoze(): Boolean =
        context.getSystemService(PowerManager::class.java)
            ?.isIgnoringBatteryOptimizations(context.packageName) ?: false

    // On Xiaomi the battery saver is what counts: "No restrictions" also allowlists the
    // app, the allowlist alone does not stop PowerKeeper freezing it, and PowerKeeper
    // drops a running VPN from the allowlist while the list follows the user's policy.
    private fun isIgnoringOptimizations(): Boolean {
        if (isXiaomi) {
            return context.packageName in noRestrictionApps()
        }
        return isExemptFromDoze()
    }

    // PowerKeeper's comma-separated "No restrictions" packages, kept for user 0 only.
    private fun noRestrictionApps(): List<String> {
        val packages = try {
            Settings.System.getString(context.contentResolver, MILLET_NO_RESTRICT_APP)
        } catch (_: SecurityException) {
            null
        }
        return packages?.split(',')?.map { it.trim() }.orEmpty()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activityBinding = binding
        binding.addActivityResultListener(activityResultListener)
    }

    override fun onDetachedFromActivityForConfigChanges() {
        detachFromActivity()
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        onAttachedToActivity(binding)
    }

    override fun onDetachedFromActivity() {
        detachFromActivity()
        resolve()
    }

    private fun detachFromActivity() {
        activityBinding?.removeActivityResultListener(activityResultListener)
        activityBinding = null
    }

    private companion object {
        val isXiaomi = Build.MANUFACTURER.equals("xiaomi", ignoreCase = true)

        // Every plugin on the activity sees every result; AppPlugin holds 1001-1004.
        const val REQUEST_CODE = 1005

        // PowerManager keeps this action @hide, yet the system broadcasts it to
        // registered receivers of the system user whenever the allowlist changes.
        const val ACTION_POWER_SAVE_WHITELIST_CHANGED =
            "android.os.action.POWER_SAVE_WHITELIST_CHANGED"

        const val MILLET_NO_RESTRICT_APP = "MILLET_NO_RESTRICT_APP"

        const val SETTINGS_PACKAGE = "com.android.settings"

        const val REQUEST_IGNORE_ACTIVITY =
            "com.android.settings.fuelgauge.RequestIgnoreBatteryOptimizations"

        const val POWERKEEPER_PACKAGE = "com.miui.powerkeeper"

        const val POWERKEEPER_POLICY_ACTIVITY = "com.miui.powerkeeper.ui.HiddenAppsConfigActivity"
    }
}
