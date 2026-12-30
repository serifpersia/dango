package com.serifpersia.dango.nativeapp

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    companion object {
        const val ACTION_QUIT = "com.serifpersia.dango.nativeapp.QUIT"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (intent?.action == ACTION_QUIT) handleQuitIntent()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.action == ACTION_QUIT) handleQuitIntent()
    }

    private fun handleQuitIntent() {
        NodeService.stop(this)
        DiscordPresenceBridge.stopActive()
        finishAndRemoveTask()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        NodeBridge(this).bind(flutterEngine)
        UpdaterBridge(this).bind(flutterEngine)
        CookieBridge(this).bind(flutterEngine)
        flutterEngine.plugins.add(DiscordPresenceBridge())
        if (Build.VERSION.SDK_INT >= 33 && ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.POST_NOTIFICATIONS), 101)
        }
    }
}
