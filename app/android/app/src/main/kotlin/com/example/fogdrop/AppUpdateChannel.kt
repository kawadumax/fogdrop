package com.example.fogdrop

import android.app.Activity
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.PackageInstaller
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.widget.Toast
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * In-app update (#111). Dart downloads and checks the APK into
 * cacheDir/updates; this hands it to Android's PackageInstaller, which shows
 * the system confirmation. Android only accepts an APK with the same package
 * name and signing key and a higher version code.
 */
class AppUpdateChannel(private val activity: Activity, messenger: BinaryMessenger) {
    companion object {
        private const val ACTION = "fogdrop.action.APP_UPDATE_STATUS"
    }

    init {
        MethodChannel(messenger, "fogdrop/app_update").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "info" -> result.success(
                        mapOf("package" to activity.packageName, "versionCode" to versionCode())
                    )
                    "canInstall" -> result.success(
                        Build.VERSION.SDK_INT < 26 || activity.packageManager.canRequestPackageInstalls()
                    )
                    "openInstallPermission" -> {
                        if (Build.VERSION.SDK_INT >= 26) {
                            activity.startActivity(
                                Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:${activity.packageName}")
                                )
                            )
                        }
                        result.success(null)
                    }
                    "install" -> {
                        install(requireNotNull(call.arguments as? String))
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                result.error("app_update", "Could not complete the update step", null)
            }
        }
    }

    private fun versionCode(): Long {
        val info = activity.packageManager.getPackageInfo(activity.packageName, 0)
        return if (Build.VERSION.SDK_INT >= 28) {
            info.longVersionCode
        } else {
            @Suppress("DEPRECATION")
            info.versionCode.toLong()
        }
    }

    private fun install(path: String) {
        val folder = File(activity.cacheDir, "updates").canonicalFile
        val apk = File(path).canonicalFile
        require(apk.parentFile == folder && apk.isFile && apk.name.endsWith(".apk"))
        val installer = activity.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        params.setAppPackageName(activity.packageName)
        val id = installer.createSession(params)
        try {
            installer.openSession(id).use { session ->
                apk.inputStream().use { input ->
                    session.openWrite("fogdrop.apk", 0, apk.length()).use { output ->
                        input.copyTo(output)
                        session.fsync(output)
                    }
                }
                val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                    (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
                val status = Intent(activity, activity.javaClass).setAction(ACTION)
                val pending = PendingIntent.getActivity(activity, id, status, flags)
                session.commit(pending.intentSender)
            }
        } catch (error: Exception) {
            installer.abandonSession(id)
            throw error
        } finally {
            apk.delete()
        }
    }

    /** Handles PackageInstaller's status. Returns true when [intent] was one. */
    fun handle(intent: Intent): Boolean {
        if (intent.action != ACTION) return false
        when (intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                val confirm = if (Build.VERSION.SDK_INT >= 33) {
                    intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
                }
                confirm?.let { activity.startActivity(it) }
            }
            PackageInstaller.STATUS_SUCCESS -> Unit
            else -> Toast.makeText(activity, "Fogdrop: update was not installed", Toast.LENGTH_LONG).show()
        }
        return true
    }
}
