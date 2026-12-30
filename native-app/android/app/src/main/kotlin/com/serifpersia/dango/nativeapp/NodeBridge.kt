package com.serifpersia.dango.nativeapp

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
    @Synchronized
    fun ensure(context: Context) {
        val payloadDir = File(context.filesDir, "payload")
        val stamp = try { context.packageManager.getPackageInfo(context.packageName, 0).lastUpdateTime } catch (_: Exception) { 0L }
        val marker = File(payloadDir, ".payload_ok_$stamp")
        val required = File(payloadDir, "package.json")
        if (marker.exists() && File(payloadDir, "server/dist/server.js").exists() && required.exists() && File(payloadDir, "client/dist/index.html").exists()) return
        if (payloadDir.exists()) payloadDir.deleteRecursively()
        payloadDir.mkdirs()
        val manifest = context.assets.open("payload/manifest.txt").bufferedReader().readLines().filter { it.isNotBlank() }
        for (entry in manifest) {
            val rel = entry.removePrefix("payload/")
            if (rel.contains("/.bin/")) continue
            val out = File(payloadDir, rel)
            out.parentFile?.mkdirs()
            try {
                context.assets.open(entry).use { input -> FileOutputStream(out).use { output -> input.copyTo(output) } }
            } catch (e: Exception) {
                Log.w(TAG, "skip payload entry $entry: ${e.message}")
            }
        }
        try {
            context.assets.open("payload/aliases.txt").bufferedReader().readLines().filter { it.isNotBlank() }.forEach { line ->
                val parts = line.trim().split(" ", limit = 2)
                if (parts.size != 2) return@forEach
                val alias = File(payloadDir, parts[0]); val target = File(payloadDir, parts[1])
                if (!target.exists()) return@forEach
                try { alias.delete(); android.system.Os.symlink(target.absolutePath, alias.absolutePath) }
                catch (_: Exception) { try { if (!alias.exists()) target.copyTo(alias, overwrite = true) } catch (_: Exception) {} }
            }
        } catch (_: Exception) {}
        payloadDir.listFiles()?.filter { it.isDirectory && it.name != "common" && it.name != "server" }?.forEach { abiDir ->
            val lib = File(abiDir, "lib"); lib.listFiles()?.filter { it.isFile }?.forEach { f ->
                val n = f.name
                val soIdx = n.indexOf(".so.")
                if (soIdx > 0) {
                    val base = n.substring(0, soIdx + 3)
                    fun link(name: String) { val dst = File(lib, name); if (!dst.exists()) try { android.system.Os.symlink(f.absolutePath, dst.absolutePath) } catch (_: Exception) { try { f.copyTo(dst, overwrite = true) } catch (_: Exception) {} } }
                    link(base)
                    val maj = n.substring(soIdx + 4).substringBefore('.')
                    if (maj.all { it.isDigit() }) link("$base.$maj")
                }
                if (n.startsWith("libsqlite3.") && n.endsWith(".so")) { listOf("libsqlite3.so","libsqlite3.so.0").forEach { a -> File(lib,a).takeIf { !it.exists() }?.let { try { android.system.Os.symlink(f.absolutePath,it.absolutePath) } catch(_:Exception){ try { f.copyTo(it,overwrite=true) } catch(_:Exception){} } } } }
            }
        }
        File(payloadDir, ".payload_ok_$stamp").writeText("ok")
        Log.i(TAG, "Payload extracted")
    }
}

class NodeBridge(private val context: Context) {
    private val scope = CoroutineScope(Dispatchers.IO + SupervisorJob())
    fun bind(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "dango/node").setMethodCallHandler { call, result ->
            when (call.method) {
                "ensurePayload" -> scope.launch { try { PayloadBootstrap.ensure(context); withContext(Dispatchers.Main) { result.success(true) } } catch (e: Exception) { Log.e("DangoNode", "ensurePayload failed", e); withContext(Dispatchers.Main) { result.error("payload", e.message, null) } } }
                "start" -> try { Log.i("DangoNode", "start requested"); NodeService.start(context); result.success(NodeService.serverUrl(context)) } catch (e: Exception) { Log.e("DangoNode", "start failed", e); result.error("start", e.message, null) }
                "stop" -> { scope.launch { NodeService.stopGracefully(context); withContext(Dispatchers.Main) { result.success(true) } } }
                "quit" -> {
                    NodeService.stop(context)
                    DiscordPresenceBridge.stopActive()
                    (context as? android.app.Activity)?.finishAndRemoveTask()
                    result.success(true)
                }
                "isHealthy" -> scope.launch { val ok = NodeService.isHealthy(NodeService.healthUrl(context)); Log.i("DangoNode", "isHealthy="); withContext(Dispatchers.Main) { result.success(ok) } }
                "serverUrl" -> result.success(NodeService.serverUrl(context))
                else -> result.notImplemented()
            }
        }
    }
}
