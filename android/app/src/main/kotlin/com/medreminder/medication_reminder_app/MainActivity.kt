package com.medreminder.medication_reminder_app

import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "com.medreminder.medication_reminder_app/auth_links"
    private val allowedHost = "medication-reminder-app-163a4.firebaseapp.com"
    private val allowedPathPrefix = "/__/auth/action"

    private var methodChannel: MethodChannel? = null
    private var pendingAuthLink: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        captureAuthLinkIfValid(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialLink" -> {
                    val link = pendingAuthLink
                    pendingAuthLink = null
                    result.success(link)
                }
                else -> result.notImplemented()
            }
        }
        methodChannel = channel
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val captured = captureAuthLinkIfValid(intent)
        if (captured != null) {
            pendingAuthLink = null
            methodChannel?.invokeMethod("onLink", captured)
        }
    }

    /**
     * Strictly accepts only HTTPS links on the project's Firebase Auth domain,
     * never logs the URL (contains one-time oobCode), and strips intent data
     * immediately so the token cannot be replayed from Android recents.
     */
    private fun captureAuthLinkIfValid(intent: Intent?): String? {
        if (intent == null || intent.action != Intent.ACTION_VIEW) return null
        val uri = intent.data ?: return null
        val isHttps = uri.scheme.equals("https", ignoreCase = true)
        val isAllowedHost = uri.host.equals(allowedHost, ignoreCase = true)
        val isAllowedPath = (uri.path ?: "").startsWith(allowedPathPrefix)
        if (!isHttps || !isAllowedHost || !isAllowedPath) return null

        val rawUrl = uri.toString()
        // Clear intent data immediately to prevent token replay or leakage.
        intent.data = null
        pendingAuthLink = rawUrl
        return rawUrl
    }
}
