package com.serifpersia.dango

import android.content.Context
import android.content.Intent
import android.util.Log
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.*
import java.io.File
import java.io.FileOutputStream
import java.util.zip.ZipInputStream

object PayloadBootstrap {
    private const val TAG = "DangoPayload"
    fun ensure(context: Context) {
        val payloadDir = File(context.filesDir, "payload")
        val marker = File(payloadDir, ".payload_ok")
        if (marker.exists() && File(payloadDir, "server/dist/server.js").exists()) return
        if (payloadDir.exists()) payloadDir.deleteRecursively()
        payloadDir.mkdirs()
        val manifest = context.assets.open("payload/manifest.txt").bufferedReader().readLines().filter { it.isNotBlank() }
        for (entry in manifest) {
            val rel = entry.removePrefix("payload/")
            val out = File(payloadDir, rel)
            out.parentFile?.mkdirs()
            context.assets.open(entry).use { input -> FileOutputStream(out).use { output -> input.copyTo(output) } }
        }
        // write aliases
        try {
            context.assets.open("payload/aliases.txt").bufferedReader().readLines().filter { it.isNotBlank() }.forEach { line ->
                val parts = line.trim().split(" ", limit = 2)
                if (parts.size != 2) return@forEach
                val alias = File(payloadDir, parts[0]); val target = File(payloadDir, parts[1])
                if (target.exists() && !alias.exists()) { target.copyTo(alias, overwrite = true) }
            }
        } catch (_: Exception) {}
        marker.writeText("ok")
        Log.i(TAG, "Payload extracted")
    }
}

class NodeBridge(private val context: Context) {
    private val scope = CoroutineScope(Dispatchers.IO + SupervisorJob())
    fun bind(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "dango/node").setMethodCallHandler { call, result ->
            when (call.method) {
                "ensurePayload" -> scope.launch { try { PayloadBootstrap.ensure(context); withContext(Dispatchers.Main) { result.success(true) } } catch (e: Exception) { withContext(Dispatchers.Main) { result.error("payload", e.message, null) } } }
                "start" -> { NodeService.start(context); result.success(NodeService.serverUrl(context)) }
                "stop" -> { scope.launch { NodeService.stopGracefully(context); withContext(Dispatchers.Main) { result.success(true) } } }
                "isHealthy" -> scope.launch { val ok = NodeService.isHealthy(NodeService.healthUrl(context)); withContext(Dispatchers.Main) { result.success(ok) } }
                "serverUrl" -> result.success(NodeService.serverUrl(context))
                else -> result.notImplemented()
            }
        }
    }
}
