package com.securevault.secure_vault

import android.app.KeyguardManager
import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.os.Build
import android.os.Bundle
import android.os.PersistableBundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// FlutterFragmentActivity is required for the system biometric / PIN prompt.
class MainActivity : FlutterFragmentActivity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        // Block screenshots, screen recording and the preview in Recents.
        window.setFlags(
            WindowManager.LayoutParams.FLAG_SECURE,
            WindowManager.LayoutParams.FLAG_SECURE
        )
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            setRecentsScreenshotEnabled(false)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "securevault/platform")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "copySensitive" -> {
                        copySensitive(call.argument<String>("text") ?: "")
                        result.success(null)
                    }
                    "clearClipboard" -> {
                        clearClipboard()
                        result.success(null)
                    }
                    "deviceLockStatus" -> {
                        val km = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
                        result.success(
                            mapOf(
                                "secure" to km.isDeviceSecure,
                                // PIN/pattern can protect keystore keys from Android 11.
                                "credentialAllowed" to (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R)
                            )
                        )
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private val clipboard get() = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager

    private fun copySensitive(text: String) {
        val clip = ClipData.newPlainText("SecureVault", text)
        // Hide the copied secret from the clipboard preview / keyboard suggestions.
        val extras = PersistableBundle()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            extras.putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true)
        } else {
            extras.putBoolean("android.content.extra.IS_SENSITIVE", true)
        }
        clip.description.extras = extras
        clipboard.setPrimaryClip(clip)
    }

    private fun clearClipboard() {
        val cb = clipboard
        // Only clear if the clipboard still holds our item (when readable).
        val label = cb.primaryClipDescription?.label
        if (label != null && label != "SecureVault") return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            cb.clearPrimaryClip()
        } else {
            cb.setPrimaryClip(ClipData.newPlainText("", ""))
        }
    }
}
