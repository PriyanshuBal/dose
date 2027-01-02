package com.medreminder.medication_reminder_app

import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val authChannelName = "com.medreminder.medication_reminder_app/auth_links"
    private val lockChannelName = "com.medreminder.medication_reminder_app/window_lock"
    private val allowedHost = "medication-reminder-app-163a4.firebaseapp.com"
    private val allowedPathPrefix = "/__/auth/action"

    private var authMethodChannel: MethodChannel? = null
    private var pendingAuthLink: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Always start locked-down; AlarmRingScreen enables lock-screen display
        // dynamically ONLY while a medication alarm is actively ringing.
        applyShowOverLockScreen(false)
        captureAuthLinkIfValid(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val authChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, authChannelName)
        authChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialLink" -> {
                    val link = pendingAuthLink
                    pendingAuthLink = null
                    result.success(link)
                }
                else -> result.notImplemented()
            }
        }
        authMethodChannel = authChannel

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, lockChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setShowOverLockScreen" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        runOnUiThread {
                            applyShowOverLockScreen(enabled)
                            result.success(null)
                        }
                    }
                    "isDeviceLocked" -> {
                        val km = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
                        result.success(km?.isKeyguardLocked ?: false)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    @Suppress("DEPRECATION")
    private fun applyShowOverLockScreen(enabled: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(enabled)
            setTurnScreenOn(enabled)
        } else {
            if (enabled) {
                window.addFlags(
                    WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                        WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
                )
            } else {
                window.clearFlags(
                    WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                        WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
                )
            }
        }
        if (enabled) {
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val captured = captureAuthLinkIfValid(intent)
        if (captured != null) {
            pendingAuthLink = null
            authMethodChannel?.invokeMethod("onLink", captured)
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
