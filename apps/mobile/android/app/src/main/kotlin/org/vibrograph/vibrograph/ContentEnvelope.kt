package org.vibrograph.vibrograph

import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

/** Versioned AES-GCM envelope. The wrapping key can remain inside Android Keystore. */
internal class ContentEnvelope {
    companion object {
        private val MAGIC = byteArrayOf(86, 71, 67, 1)
        private const val IV_SIZE = 12
        private const val KEY_SIZE = 32
        private const val TAG_SIZE = 16
        private const val WRAPPED_KEY_SIZE = KEY_SIZE + TAG_SIZE
        private const val WRAP_IV_END = 4 + IV_SIZE
        private const val WRAPPED_KEY_END = WRAP_IV_END + WRAPPED_KEY_SIZE
        private const val HEADER_SIZE = WRAPPED_KEY_END + IV_SIZE
    }

    private val random = SecureRandom()

    private fun cipher(key: SecretKey, mode: Int, context: String, iv: ByteArray? = null): Cipher =
        Cipher.getInstance("AES/GCM/NoPadding").apply {
            if (iv == null) init(mode, key)
            else init(mode, key, GCMParameterSpec(TAG_SIZE * 8, iv))
            updateAAD(context.toByteArray(Charsets.UTF_8))
        }

    fun seal(wrappingKey: SecretKey, name: String, plaintext: ByteArray): ByteArray {
        val raw = ByteArray(KEY_SIZE).also(random::nextBytes)
        try {
            val wrap = cipher(wrappingKey, Cipher.ENCRYPT_MODE, "key:v1:$name")
            val wrapped = wrap.doFinal(raw)
            val data = cipher(SecretKeySpec(raw, "AES"), Cipher.ENCRYPT_MODE, "data:v1:$name")
            check(wrap.iv.size == IV_SIZE && wrapped.size == WRAPPED_KEY_SIZE && data.iv.size == IV_SIZE)
            return MAGIC + wrap.iv + wrapped + data.iv + data.doFinal(plaintext)
        } finally {
            raw.fill(0)
        }
    }

    fun open(wrappingKey: SecretKey, name: String, bytes: ByteArray): ByteArray {
        require(bytes.size >= HEADER_SIZE + TAG_SIZE && bytes.copyOfRange(0, MAGIC.size).contentEquals(MAGIC))
        val wrap = cipher(wrappingKey, Cipher.DECRYPT_MODE, "key:v1:$name", bytes.copyOfRange(MAGIC.size, WRAP_IV_END))
        val raw = wrap.doFinal(bytes, WRAP_IV_END, WRAPPED_KEY_SIZE)
        try {
            val data = cipher(SecretKeySpec(raw, "AES"), Cipher.DECRYPT_MODE, "data:v1:$name",
                bytes.copyOfRange(WRAPPED_KEY_END, HEADER_SIZE))
            return data.doFinal(bytes, HEADER_SIZE, bytes.size - HEADER_SIZE)
        } finally {
            raw.fill(0)
        }
    }
}
