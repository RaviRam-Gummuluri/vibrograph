package org.vibrograph.vibrograph

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey

/** Envelope encryption with a fresh per-write content key and a device-local wrapping key. */
internal class SecureContentChannel {
    private val alias = "vibrograph.content.v1"
    private val envelope = ContentEnvelope()

    private fun wrappingKey(create: Boolean): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(alias, null) as? SecretKey)?.let { return it }
        check(create)
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
            init(KeyGenParameterSpec.Builder(alias,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setKeySize(256)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setRandomizedEncryptionRequired(true)
                .build())
            generateKey()
        }
    }

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, "vibrograph/secure_content",
            io.flutter.plugin.common.StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue()).setMethodCallHandler { call, result ->
            try {
                val name = requireNotNull(call.argument<String>("name"))
                val bytes = requireNotNull(call.argument<ByteArray>("bytes"))
                require(name.matches(Regex("[a-z0-9][a-z0-9.-]{0,150}")) && bytes.size <= 9 * 1024 * 1024)
                when (call.method) {
                    "seal" -> result.success(envelope.seal(wrappingKey(true), name, bytes))
                    "open" -> result.success(envelope.open(wrappingKey(false), name, bytes))
                    else -> result.notImplemented()
                }
            } catch (error: Exception) {
                result.error("SECURE_CONTENT_FAILED", "Encrypted storage unavailable or damaged", null)
            }
        }
    }
}
