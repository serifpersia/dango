package com.serifpersia.dango.nativeapp

import android.app.Activity
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference

/**
 * Publishes activity through Discord's Social SDK RPC transport, which binds
 * to the signed-in Discord Android app using the activity it was given.
 * Android drops that binding with the activity, so a new activity gets a new
 * client (and so does a client whose updates keep failing).
 */
class DiscordPresenceBridge : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityAware {
    private lateinit var channel: MethodChannel
    private val handler = Handler(Looper.getMainLooper())
    private var activity: Activity? = null
    private var clientActivity = WeakReference<Activity>(null)
    private var clientStartedAt = 0L
    private var appId = 0L
    private var running = false
    private var loaded = false
    private var lastStatus = -1
    private var fastUntilMs = 0L
    private val tick = object : Runnable {
        override fun run() {
            if (!running) return
            val status = nativeTick()
            if (status != lastStatus) {
                lastStatus = status
                fastUntilMs = SystemClock.elapsedRealtime() + FAST_POLL_WINDOW_MS
            }
            val delay = if (SystemClock.elapsedRealtime() < fastUntilMs) FAST_POLL_MS else IDLE_POLL_MS
            handler.postDelayed(this, delay)
        }
    }

    private fun boostPolling() {
        fastUntilMs = SystemClock.elapsedRealtime() + FAST_POLL_WINDOW_MS
        if (running) {
            handler.removeCallbacks(tick)
            handler.post(tick)
        }
    }

    private fun ensureStarted(): Boolean {
        if (running) return true
        val host = activity ?: return false
        val id = appId
        if (id == 0L) return false
        running = startClient(host, id)
        if (running) boostPolling()
        return running
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        instance = this
        channel = MethodChannel(binding.binaryMessenger, "com.serifpersia.dango/discord")
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "initialize" -> {
                    call.argument<Number>("appId")?.let { appId = it.toLong() }
                    result.success(ensureStarted())
                }
                "update" -> {
                    ensureStarted()
                    renewFailedClient()
                    if (running) {
                        nativeUpdate(
                            call.argument<String>("title") ?: "",
                            call.argument<String>("state") ?: "",
                            call.argument<String>("image") ?: "",
                            call.argument<Number>("type")?.toInt() ?: 3,
                            call.argument<Number>("start")?.toLong() ?: 0L,
                            call.argument<Number>("end")?.toLong() ?: 0L,
                        )
                        boostPolling()
                    }
                    result.success(null)
                }
                "clear" -> {
                    if (running) {
                        nativeClear()
                        boostPolling()
                    }
                    result.success(null)
                }
                "shutdown" -> {
                    stop()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (_: ClassNotFoundException) {
            result.success(false)
        } catch (_: LinkageError) {
            result.error("sdk_unavailable", "Discord SDK is unavailable in this build.", null)
        } catch (_: Exception) {
            result.error("discord_unavailable", "Unable to connect to Discord.", null)
        }
    }

    private fun startClient(host: Activity, id: Long): Boolean {
        val init = Class.forName("com.discord.socialsdk.DiscordSocialSdkInit")
        init.getMethod("setEngineActivity", Activity::class.java).invoke(null, host)
        if (!loaded) {
            System.loadLibrary("dango_discord")
            loaded = true
        }
        clientActivity = WeakReference(host)
        clientStartedAt = SystemClock.elapsedRealtime()
        return nativeStart(id)
    }

    private fun renewClient(host: Activity): Boolean {
        try {
            nativeStop()
            running = startClient(host, appId)
        } catch (_: Exception) {
            running = false
        } catch (_: LinkageError) {
            running = false
        }
        if (!running) {
            handler.removeCallbacks(tick)
            lastStatus = 2
        }
        return running
    }

    private fun renewFailedClient() {
        val host = activity ?: return
        if (!running || lastStatus != 2) return
        if (SystemClock.elapsedRealtime() - clientStartedAt < CLIENT_RENEWAL_MS) return
        if (!discordInstalled(host)) return
        if (renewClient(host)) lastStatus = 0
    }

    private fun discordInstalled(host: Activity): Boolean = try {
        host.packageManager.getPackageInfo("com.discord", 0)
        true
    } catch (_: Exception) {
        false
    }

    private fun stop() {
        handler.removeCallbacks(tick)
        if (running) nativeStop()
        running = false
        lastStatus = -1
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        stop()
        if (instance === this) instance = null
        channel.setMethodCallHandler(null)
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        val host = binding.activity
        activity = host
        if (!running) return
        if (clientActivity.get() === host) return
        if (renewClient(host)) lastStatus = -1
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        onAttachedToActivity(binding)
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activity = null
    }

    override fun onDetachedFromActivity() {
        activity = null
        stop()
    }

    private external fun nativeStart(appId: Long): Boolean
    private external fun nativeTick(): Int
    private external fun nativeUpdate(
        title: String,
        state: String,
        image: String,
        type: Int,
        start: Long,
        end: Long,
    )
    private external fun nativeClear()
    private external fun nativeStop()

    companion object {
        private const val CLIENT_RENEWAL_MS = 120_000L
        private const val FAST_POLL_MS = 100L
        private const val IDLE_POLL_MS = 1500L
        private const val FAST_POLL_WINDOW_MS = 3000L
        @Volatile
        private var instance: DiscordPresenceBridge? = null
        fun stopActive() {
            instance?.stop()
        }
    }
}
