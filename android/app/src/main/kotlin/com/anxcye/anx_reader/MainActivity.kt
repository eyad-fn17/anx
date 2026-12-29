package com.anxcye.anx_reader

import java.io.File
import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.CancellationSignal
import android.provider.MediaStore
import android.os.Environment
import android.content.ContentValues
import android.content.pm.PackageManager
import android.content.Intent
import android.os.Build
import android.os.Bundle
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        requestHighestRefreshRate()
        noteWidgetTap(intent)
    }

    override fun onPause() {
        super.onPause()
        BookWidgetProvider.refresh(this)
    }

    // Left for the Flutter side to pick up when it resumes.
    private fun noteWidgetTap(intent: Intent?) {
        if (intent?.getBooleanExtra(BookWidgetProvider.OPEN_LAST_BOOK, false) != true) return
        intent.removeExtra(BookWidgetProvider.OPEN_LAST_BOOK)
        getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE)
            .edit().putBoolean("flutter.openLastBook", true).apply()
    }

    // Some devices keep apps at 60 Hz unless a faster mode is requested.
    private fun requestHighestRefreshRate() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        @Suppress("DEPRECATION")
        val display = windowManager.defaultDisplay
        val current = display.mode
        val best = display.supportedModes
            .filter {
                it.physicalWidth == current.physicalWidth &&
                    it.physicalHeight == current.physicalHeight
            }
            .maxByOrNull { it.refreshRate } ?: return
        window.attributes = window.attributes.apply { preferredDisplayModeId = best.modeId }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        // Ensure the latest intent is stored so plugins relying on Activity#getIntent can read it.
        setIntent(intent)
        noteWidgetTap(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "anx/lock")
            .setMethodCallHandler { call, result ->
                if (call.method != "unlock") {
                    result.notImplemented()
                } else {
                    unlock(call.argument<String>("title") ?: "", result)
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "anx/backup")
            .setMethodCallHandler { call, result ->
                val path = call.argument<String>("path")
                val name = call.argument<String>("name")
                if (call.method != "saveToDownloads" || path == null || name == null) {
                    result.notImplemented()
                } else {
                    Thread {
                        val saved = saveToDownloads(path, name)
                        runOnUiThread { result.success(saved) }
                    }.start()
                }
            }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            INSTALL_INFO_CHANNEL
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "getInstallInfo" -> {
                    try {
                        val packageInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                            packageManager.getPackageInfo(
                                packageName,
                                PackageManager.PackageInfoFlags.of(0),
                            )
                        } else {
                            @Suppress("DEPRECATION")
                            packageManager.getPackageInfo(packageName, 0)
                        }
                        result.success(
                            hashMapOf(
                                "firstInstallTime" to packageInfo.firstInstallTime,
                                "lastUpdateTime" to packageInfo.lastUpdateTime,
                            ),
                        )
                    } catch (e: Exception) {
                        result.error("PACKAGE_INFO_ERROR", e.message, null)
                    }
                }

                else -> result.notImplemented()
            }
        }
    }

    private var pendingUnlock: MethodChannel.Result? = null

    private fun finishUnlock(ok: Boolean) {
        pendingUnlock?.success(ok)
        pendingUnlock = null
    }

    // Replies true or false, or null when the phone has no screen lock.
    private fun unlock(title: String, result: MethodChannel.Result) {
        val keyguard = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M || !keyguard.isDeviceSecure) {
            result.success(null)
            return
        }
        if (pendingUnlock != null) {
            result.success(false)
            return
        }
        pendingUnlock = result
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val builder = BiometricPrompt.Builder(this).setTitle(title)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                builder.setAllowedAuthenticators(
                    BiometricManager.Authenticators.BIOMETRIC_WEAK or
                        BiometricManager.Authenticators.DEVICE_CREDENTIAL,
                )
            } else {
                @Suppress("DEPRECATION")
                builder.setDeviceCredentialAllowed(true)
            }
            builder.build().authenticate(
                CancellationSignal(),
                mainExecutor,
                object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(
                        r: BiometricPrompt.AuthenticationResult,
                    ) = finishUnlock(true)

                    override fun onAuthenticationError(code: Int, message: CharSequence) =
                        finishUnlock(false)
                },
            )
        } else {
            @Suppress("DEPRECATION")
            val intent = keyguard.createConfirmDeviceCredentialIntent(title, null)
            @Suppress("DEPRECATION")
            startActivityForResult(intent, UNLOCK_REQUEST)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == UNLOCK_REQUEST) {
            finishUnlock(resultCode == Activity.RESULT_OK)
        } else {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    companion object {
        private const val UNLOCK_REQUEST = 7301
        private const val INSTALL_INFO_CHANNEL = "com.anxcye.anx_reader/install_info"
    }

    private fun saveToDownloads(path: String, name: String): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return false
        return try {
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                put(MediaStore.MediaColumns.MIME_TYPE, "application/zip")
                put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
            }
            val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
            val output = uri?.let { contentResolver.openOutputStream(it) }
            output?.use { out -> File(path).inputStream().use { it.copyTo(out) } } != null
        } catch (e: Exception) {
            false
        }
    }
}
