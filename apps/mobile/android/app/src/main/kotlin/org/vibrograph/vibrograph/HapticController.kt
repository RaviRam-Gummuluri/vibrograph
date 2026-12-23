package org.vibrograph.vibrograph

import android.content.Context
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager

@Suppress("DEPRECATION")
internal class HapticController(
    context: Context,
    private val isFocused: () -> Boolean,
) {
    private val vibrator: Vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        context.getSystemService(VibratorManager::class.java).defaultVibrator
    } else {
        context.getSystemService(Vibrator::class.java)
    }

    fun cancel() = vibrator.cancel()

    fun setBoundaryBuzz(enabled: Boolean) {
        cancel()
        if (!enabled || !vibrator.hasVibrator() || !isFocused()) return

        val timings = longArrayOf(0, 800)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val strength = if (vibrator.hasAmplitudeControl()) 200 else VibrationEffect.DEFAULT_AMPLITUDE
            vibrator.vibrate(VibrationEffect.createWaveform(timings, intArrayOf(0, strength), 1))
        } else {
            vibrator.vibrate(timings, 0)
        }
    }

    fun pulseRegion(cadenceMs: Int, amplitude: Int) {
        cancel()
        if (!vibrator.hasVibrator() || !isFocused()) return

        val period = cadenceMs.coerceIn(180, 650).toLong()
        val strength = amplitude.coerceIn(1, 255)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && vibrator.hasAmplitudeControl()) {
            vibrator.vibrate(VibrationEffect.createWaveform(
                longArrayOf(0, 55, period - 55),
                intArrayOf(0, strength, 0),
                1,
            ))
        } else {
            val onTime = (25 + strength * 55 / 255).toLong()
            vibrator.vibrate(longArrayOf(0, onTime, period - onTime), 0)
        }
    }

    fun testMotor() {
        if (!vibrator.hasVibrator() || !isFocused()) return
        cancel()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            vibrator.vibrate(VibrationEffect.createOneShot(180, VibrationEffect.DEFAULT_AMPLITUDE))
        } else {
            vibrator.vibrate(180)
        }
    }
}
