package com.example.fogdrop

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Keeps the paired device's credential (fogdrop-private#203).
 *
 * The credential is sealed with AES-GCM under a key in the Android Keystore and
 * written to noBackupFilesDir. The key alias, file name and channel name are the
 * ones the test and Dogfood builds already used, so their pairings survive the
 * update.
 */
class VaultChannel(context: Context, messenger: BinaryMessenger) {
    private val alias = "fogdrop.sync-preview.v1"
    private val vault = AtomicFile(File(context.noBackupFilesDir, "fogdrop-preview-session"))

    init {
        MethodChannel(messenger, "fogdrop/preview_vault").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "read" -> result.success(read())
                    "write" -> {
                        write(requireNotNull(call.arguments as? String))
                        result.success(null)
                    }
                    "clear" -> {
                        store().deleteEntry(alias)
                        vault.delete()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                result.error("vault", "Could not access the saved connection", null)
            }
        }
    }

    private fun store() = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    private fun key(create: Boolean): SecretKey? {
        (store().getKey(alias, null) as? SecretKey)?.let { return it }
        if (!create) return null
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
            .apply {
                init(
                    KeyGenParameterSpec.Builder(
                        alias,
                        KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
                    )
                        .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                        .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                        .build(),
                )
            }.generateKey()
    }

    private fun read(): String? {
        if (!vault.baseFile.exists()) return null
        val secret = key(false)
        if (secret == null) {
            vault.delete()
            return null
        }
        val record = vault.readFully()
        require(record.size in 29..4096)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, secret, GCMParameterSpec(128, record.copyOfRange(0, 12)))
        return cipher.doFinal(record.copyOfRange(12, record.size)).toString(Charsets.UTF_8)
    }

    private fun write(value: String) {
        val plaintext = value.toByteArray(Charsets.UTF_8)
        require(plaintext.size in 1..2048)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, requireNotNull(key(true)))
        require(cipher.iv.size == 12)
        val sealed = cipher.iv + cipher.doFinal(plaintext)
        val out = vault.startWrite()
        try {
            out.write(sealed)
            vault.finishWrite(out)
        } catch (error: Exception) {
            vault.failWrite(out)
            throw error
        }
    }
}
