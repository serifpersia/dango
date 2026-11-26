package com.serifpersia.dango

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.net.wifi.WifiManager
import android.os.IBinder
import android.os.PowerManager
import android.util.Log
import androidx.core.app.NotificationCompat
import kotlinx.coroutines.*
import java.io.BufferedReader
import java.io.File
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.TimeUnit

class NodeService : Service() {
    companion object {
        const val TAG = "DangoNode"
        const val CHANNEL_ID = "dango_node"
        const val NOTIFICATION_ID = 1
        const val ACTION_STOP = "com.serifpersia.dango.STOP"
        private const val DEFAULT_PORT = 3000
        var isRunning = false
            private set
        fun serverPort(context: Context): Int = DEFAULT_PORT
        fun serverUrl(context: Context): String = "http://127.0.0.1:${serverPort(context)}"
        fun healthUrl(context: Context): String = "${serverUrl(context)}/api/health"
        fun isHealthy(url: String): Boolean {
            var conn: HttpURLConnection? = null
            return try {
                conn = URL(url).openConnection() as HttpURLConnection
                conn.connectTimeout = 2000; conn.readTimeout = 2000; conn.connect()
                if (conn.responseCode != 200) return false
                val body = try { conn.inputStream.bufferedReader().readText() } catch (_: Exception) { "" }
                body.contains("\"ready\":true") || body.contains("\"ready\": true")
            } catch (_: Exception) { false } finally { try { conn?.disconnect() } catch (_: Exception) {} }
        }
        fun start(context: Context) { context.startForegroundService(Intent(context, NodeService::class.java)) }
        fun stop(context: Context) { try { context.startService(Intent(context, NodeService::class.java).apply { action = ACTION_STOP }) } catch (_: Exception) {} }
        suspend fun stopGracefully(context: Context) {
            requestShutdownStatic(context)
            for (i in 1..40) { if (!isHealthy(healthUrl(context))) break; kotlinx.coroutines.delay(250) }
            stop(context)
        }
        private fun requestShutdownStatic(context: Context) {
            try {
                val conn = URL(serverUrl(context) + "/api/internal/shutdown").openConnection() as HttpURLConnection
                conn.requestMethod = "POST"; conn.connectTimeout = 2000; conn.readTimeout = 2000; conn.connect(); try { conn.inputStream.readBytes() } catch (_: Exception) {}; conn.disconnect()
            } catch (_: Exception) {}
        }
    }

    private var nodeProcess: Process? = null
    private val scope = CoroutineScope(Dispatchers.IO + SupervisorJob())
    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null

    override fun onBind(intent: Intent?): IBinder? = null
    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
        val powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = powerManager.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "dango:node_cpu_wakelock").apply { setReferenceCounted(false); acquire(24 * 60 * 60 * 1000L) }
        val wifiManager = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
        wifiLock = wifiManager?.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "dango:node_wifi_lock")?.apply { setReferenceCounted(false); acquire() }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) { scope.launch { requestGracefulShutdown(); stopNode(); stopForeground(STOP_FOREGROUND_REMOVE); stopSelf() }; return START_NOT_STICKY }
        startForeground(NOTIFICATION_ID, buildNotification("dango server is starting..."))
        if (!isRunning) scope.launch { startDango() }
        return START_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        scope.launch { requestGracefulShutdown(); stopNode(); stopForeground(STOP_FOREGROUND_REMOVE); stopSelf() }
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() { scope.launch { requestGracefulShutdown() }; stopNode(); try { if (wakeLock?.isHeld == true) wakeLock?.release() } catch (_: Exception) {}; try { if (wifiLock?.isHeld == true) wifiLock?.release() } catch (_: Exception) {}; scope.cancel(); super.onDestroy() }

    private suspend fun requestGracefulShutdown() {
        try {
            val conn = URL(serverUrl(this@NodeService) + "/api/internal/shutdown").openConnection() as HttpURLConnection
            conn.requestMethod = "POST"; conn.connectTimeout = 2000; conn.readTimeout = 2000; conn.connect(); try { conn.inputStream.readBytes() } catch (_: Exception) {}; conn.disconnect()
        } catch (_: Exception) {}
        for (i in 1..40) { if (!isHealthy(healthUrl(this@NodeService))) break; delay(250) }
    }

    private fun startDango() {
        try {
            val payloadDir = File(filesDir, "payload")
            val dataDir = File(filesDir, "data"); dataDir.mkdirs()
            val nativeLibDir = applicationInfo.nativeLibraryDir
            val nodeBin = File(nativeLibDir, "libnode.so")
            val libDir = File(payloadDir, "lib")
            val serverJs = File(payloadDir, "server/dist/server.js")
            if (!serverJs.exists()) { Log.e(TAG, "Server not found: ${serverJs.absolutePath}"); return }
            val pb = ProcessBuilder(nodeBin.absolutePath, serverJs.absolutePath)
            pb.directory(File(payloadDir, "server"))
            pb.environment().apply {
                put("HOME", dataDir.absolutePath)
                put("PATH", "$nativeLibDir:${payloadDir.absolutePath}/bin:/system/bin")
                put("LD_LIBRARY_PATH", libDir.absolutePath)
                put("OPENSSL_CONF", File(payloadDir, "etc/tls/openssl.cnf").absolutePath)
                put("NODE_PATH", File(payloadDir, "lib/node_modules").absolutePath)
                put("NODE_ENV", "production")
                put("PORT", "${serverPort(this@NodeService)}")
                put("HOST", "127.0.0.1")
                put("XDG_DATA_HOME", File(dataDir, ".local/share").absolutePath)
            }
            pb.redirectErrorStream(true)
            nodeProcess = pb.start(); isRunning = true
            scope.launch { watchReady() }
            val reader = BufferedReader(InputStreamReader(nodeProcess!!.inputStream))
            while (nodeProcess?.isAlive == true) { val line = reader.readLine() ?: break; Log.i(TAG, line) }
            nodeProcess?.waitFor()
        } catch (e: Exception) { Log.e(TAG, "Failed to start", e) }
        finally { isRunning = false }
    }

    private suspend fun watchReady() {
        for (i in 1..120) { if (!isRunning) return; if (isHealthy(healthUrl(this))) { updateNotification("dango server is running"); return }; delay(1000) }
    }

    private fun stopNode() { nodeProcess?.let { try { it.destroy(); if (!it.waitFor(5, TimeUnit.SECONDS)) it.destroyForcibly() } catch (_: Exception) {} }; nodeProcess = null; isRunning = false }
    private fun createNotificationChannel() { getSystemService(NotificationManager::class.java).createNotificationChannel(NotificationChannel(CHANNEL_ID, "dango server", NotificationManager.IMPORTANCE_LOW)) }
    private fun buildNotification(text: String): Notification {
        val contentIntent = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val stopIntent = PendingIntent.getService(this, 1, Intent(this, NodeService::class.java).setAction(ACTION_STOP), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        return NotificationCompat.Builder(this, CHANNEL_ID).setContentTitle("dango").setContentText(text).setSmallIcon(android.R.drawable.ic_menu_send).setContentIntent(contentIntent).addAction(android.R.drawable.ic_menu_close_clear_cancel, "Stop", stopIntent).setOngoing(true).build()
    }
    private fun updateNotification(text: String) { getSystemService(NotificationManager::class.java).notify(NOTIFICATION_ID, buildNotification(text)) }
}
