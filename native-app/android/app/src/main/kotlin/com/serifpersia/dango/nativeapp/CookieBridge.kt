package com.serifpersia.dango.nativeapp

import android.net.Uri
import android.webkit.CookieManager
import android.webkit.WebSettings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class CookieBridge(private val activity: FlutterActivity) {
    companion object {
        const val CHANNEL = "dango/cookies"
    }

    fun bind(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getCookies" -> {
                    val url = call.argument<String>("url")
                    if (url.isNullOrBlank()) {
                        result.error("args", "Missing url", null)
                        return@setMethodCallHandler
                    }
                    val cm = CookieManager.getInstance()
                    cm.setAcceptCookie(true)
                    cm.flush()
                    result.success(cm.getCookie(url) ?: "")
                }
                "expireCookie" -> {
                    val url = call.argument<String>("url")
                    val name = call.argument<String>("name")
                    if (url.isNullOrBlank() || name.isNullOrBlank()) {
                        result.error("args", "Missing url or name", null)
                        return@setMethodCallHandler
                    }
                    val cm = CookieManager.getInstance()
                    cm.setAcceptCookie(true)
                    cm.setCookie(url, "$name=; Max-Age=0; Path=/")
                    val host = Uri.parse(url).host
                    if (!host.isNullOrBlank()) {
                        cm.setCookie(url, "$name=; Max-Age=0; Path=/; Domain=.$host")
                        val parts = host.split('.')
                        if (parts.size > 2) {
                            val apex = parts.takeLast(2).joinToString(".")
                            cm.setCookie(url, "$name=; Max-Age=0; Path=/; Domain=.$apex")
                        }
                    }
                    cm.flush()
                    result.success(true)
                }
                "getDefaultUserAgent" -> {
                    try {
                        result.success(WebSettings.getDefaultUserAgent(activity))
                    } catch (e: Exception) {
                        result.error("ua", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
