package com.example.fogdrop

import android.content.Intent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Hands text shared from other apps (Android's share menu, ACTION_SEND text/plain)
 * to Flutter. Dart asks with "take" when it is ready to show the composer; a share
 * that arrives while the app is open sends "available" so Dart asks again.
 * A shared item is handed over once.
 */
class ShareIntentChannel(messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "fogdrop/share")
    private var pending: Map<String, Any?>? = null

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "take" -> {
                    result.success(pending)
                    pending = null
                }
                else -> result.notImplemented()
            }
        }
    }

    /** [launch] is true when the share started this activity, false for onNewIntent. */
    fun receive(intent: Intent?, launch: Boolean) {
        val share = read(intent) ?: return
        pending = share + ("launch" to launch)
        if (!launch) channel.invokeMethod("available", null)
    }

    private fun read(intent: Intent?): Map<String, Any?>? {
        if (intent == null || intent.action != Intent.ACTION_SEND) return null
        // Reopening from Recents re-delivers the old intent; it was already handled.
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return null
        if (intent.type?.startsWith("text/") != true) return null
        val text = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()?.take(MAX_TEXT)
        val subject = intent.getCharSequenceExtra(Intent.EXTRA_SUBJECT)?.toString()?.take(MAX_SUBJECT)
        if (text.isNullOrBlank() && subject.isNullOrBlank()) return null
        return mapOf("text" to text, "subject" to subject)
    }

    private companion object {
        const val MAX_TEXT = 20000
        const val MAX_SUBJECT = 500
    }
}
