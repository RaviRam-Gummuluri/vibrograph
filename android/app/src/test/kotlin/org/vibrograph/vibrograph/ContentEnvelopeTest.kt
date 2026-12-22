package org.vibrograph.vibrograph

import org.junit.Assert.*
import org.junit.Test
import javax.crypto.KeyGenerator

class ContentEnvelopeTest {
    private val envelope = ContentEnvelope()
    private val key = KeyGenerator.getInstance("AES").apply { init(256) }.generateKey()
    private val name = "published-heart.v1.json"
    private val plaintext = "a diagram package".toByteArray()

    @Test fun roundTripAndFreshKeys() {
        val first = envelope.seal(key, name, plaintext)
        val second = envelope.seal(key, name, plaintext)
        assertArrayEquals(plaintext, envelope.open(key, name, first))
        assertArrayEquals(plaintext, envelope.open(key, name, second))
        assertFalse(first.contentEquals(second))
        assertEquals(plaintext.size + 92, first.size)
    }

    @Test fun tamperingAndDifferentInstallationAreRejected() {
        val sealed = envelope.seal(key, name, plaintext)
        for (offset in listOf(0, 4, 16, 64, 76, sealed.lastIndex)) {
            val changed = sealed.copyOf()
            changed[offset] = (changed[offset].toInt() xor 1).toByte()
            assertThrows(Exception::class.java) { envelope.open(key, name, changed) }
        }
        assertThrows(Exception::class.java) { envelope.open(key, "other.json", sealed) }
        val otherKey = KeyGenerator.getInstance("AES").apply { init(256) }.generateKey()
        assertThrows(Exception::class.java) { envelope.open(otherKey, name, sealed) }
        assertThrows(Exception::class.java) { envelope.open(key, name, sealed.copyOf(30)) }
    }
}
