package org.vibrograph.vibrograph

import android.os.Build
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.speech.RecognizerIntent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import kotlin.math.roundToInt

@Suppress("DEPRECATION")
class MainActivity : FlutterActivity() {
    private var pdfResult: MethodChannel.Result? = null
    private var speechResult: MethodChannel.Result? = null
    private var pdfUri: Uri? = null
    private val motor: Vibrator by lazy {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            getSystemService(VibratorManager::class.java).defaultVibrator
        } else {
            getSystemService(Vibrator::class.java)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        SecureContent().register(flutterEngine.dartExecutor.binaryMessenger)
        registerVisionLabels(flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "vibrograph/student")
            .setMethodCallHandler { call, result ->
                if (call.method != "listen") {
                    result.notImplemented()
                } else if (speechResult != null) {
                    result.error("SPEECH_BUSY", null, null)
                } else {
                    speechResult = result
                    try {
                        startActivityForResult(
                            Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                                .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                                .putExtra(RecognizerIntent.EXTRA_PROMPT, "Which diagram would you like to explore?")
                                .putExtra(RecognizerIntent.EXTRA_LANGUAGE, "en")
                                .putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1),
                            4013
                        )
                    } catch (error: android.content.ActivityNotFoundException) {
                        speechResult = null
                        result.error("SPEECH_UNAVAILABLE", null, null)
                    }
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "vibrograph/pdf")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pick" -> {
                        if (pdfResult != null) {
                            result.error("PICKER_BUSY", "A document picker is already open", null)
                        } else {
                            pdfResult = result
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
                                .addCategory(Intent.CATEGORY_OPENABLE)
                                .setType("application/pdf")
                            try {
                                startActivityForResult(intent, 4012)
                            } catch (error: android.content.ActivityNotFoundException) {
                                pdfResult = null
                                result.error("PICKER_UNAVAILABLE", error.message, null)
                            }
                        }
                    }
                    "render" -> readPdf(result) { renderer ->
                        val index = requireNotNull(call.argument<Int>("index"))
                        renderer.openPage(index).use { page ->
                            val scale = 1536.0 / maxOf(page.width, page.height)
                            val bitmap = Bitmap.createBitmap(
                                maxOf(1, (page.width * scale).roundToInt()),
                                maxOf(1, (page.height * scale).roundToInt()),
                                Bitmap.Config.ARGB_8888,
                            )
                            try {
                                bitmap.eraseColor(Color.WHITE)
                                page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                                ByteArrayOutputStream().use { stream ->
                                    bitmap.compress(Bitmap.CompressFormat.PNG, 100, stream)
                                    stream.toByteArray()
                                }
                            } finally {
                                bitmap.recycle()
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "vibrograph/library")
            .setMethodCallHandler { call, result ->
                if (call.method == "directory") {
                    result.success(java.io.File(filesDir, "diagrams").absolutePath)
                } else {
                    result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "vibrograph/haptics")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "mode" -> {
                        updateVibration(call.arguments as Int)
                        result.success(null)
                    }
                    "region" -> {
                        pulseRegion(
                            requireNotNull(call.argument<Int>("cadenceMs")),
                            requireNotNull(call.argument<Int>("amplitude")),
                        )
                        result.success(null)
                    }
                    "test" -> {
                        if (motor.hasVibrator() && hasWindowFocus()) {
                            motor.cancel()
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                                motor.vibrate(VibrationEffect.createOneShot(180, VibrationEffect.DEFAULT_AMPLITUDE))
                            } else {
                                motor.vibrate(180)
                            }
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == 4013) {
            val result = speechResult
            speechResult = null
            result?.success(if (resultCode == RESULT_OK) {
                data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull()
            } else null)
            return
        }
        if (requestCode != 4012) return
        val result = pdfResult ?: return
        pdfResult = null
        pdfUri = if (resultCode == RESULT_OK) data?.data else null
        if (pdfUri == null) result.success(null)
        else readPdf(result) { it.pageCount }
    }

    private fun readPdf(result: MethodChannel.Result, read: (PdfRenderer) -> Any) {
        val uri = pdfUri
        Thread {
            try {
                val descriptor = requireNotNull(
                    contentResolver.openFileDescriptor(requireNotNull(uri), "r")
                )
                val renderer = try {
                    PdfRenderer(descriptor)
                } catch (error: Exception) {
                    descriptor.close()
                    throw error
                }
                val value = renderer.use(read)
                runOnUiThread { result.success(value) }
            } catch (error: Exception) {
                runOnUiThread { result.error("PDF_FAILED", error.message, null) }
            }
        }.start()
    }

    private fun updateVibration(mode: Int) {
        motor.cancel()
        if (mode == 0 || !motor.hasVibrator() || !hasWindowFocus()) return
        val line = mode < 0
        val timings = if (line) longArrayOf(0, 800) else longArrayOf(0, 45, 205)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val amplitude = if (line) 200 else 75
            val amplitudes = IntArray(timings.size)
            amplitudes[1] = if (motor.hasAmplitudeControl()) amplitude
                else VibrationEffect.DEFAULT_AMPLITUDE
            motor.vibrate(VibrationEffect.createWaveform(timings, amplitudes, 1))
        } else {
            motor.vibrate(timings, 0)
        }
    }

    private fun pulseRegion(cadenceMs: Int, amplitude: Int) {
        motor.cancel()
        if (!motor.hasVibrator() || !hasWindowFocus()) return
        val period = cadenceMs.coerceIn(180, 650).toLong()
        val strength = amplitude.coerceIn(1, 255)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && motor.hasAmplitudeControl()) {
            motor.vibrate(VibrationEffect.createWaveform(
                longArrayOf(0, 55, period - 55), intArrayOf(0, strength, 0), 1,
            ))
        } else {
            val onTime = (25 + strength * 55 / 255).toLong()
            motor.vibrate(longArrayOf(0, onTime, period - onTime), 0)
        }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (!hasFocus) motor.cancel()
    }

    override fun onPause() {
        motor.cancel()
        super.onPause()
    }
}

