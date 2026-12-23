package org.vibrograph.vibrograph

import android.content.ActivityNotFoundException
import android.content.Intent
import android.speech.RecognizerIntent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

@Suppress("DEPRECATION")
class MainActivity : FlutterActivity() {
    companion object {
        private const val SPEECH_REQUEST_CODE = 4013
    }

    private var pendingSpeechResult: MethodChannel.Result? = null
    private val haptics by lazy { HapticController(this, ::hasWindowFocus) }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        SecureContentChannel().register(messenger)
        MethodChannel(messenger, "vibrograph/student").setMethodCallHandler { call, result ->
            if (call.method == "listen") startSpeechRecognition(result)
            else result.notImplemented()
        }
        MethodChannel(messenger, "vibrograph/library").setMethodCallHandler { call, result ->
            if (call.method == "directory") {
                result.success(File(filesDir, "diagrams").absolutePath)
            } else {
                result.notImplemented()
            }
        }
        MethodChannel(messenger, "vibrograph/haptics").setMethodCallHandler { call, result ->
            when (call.method) {
                "mode" -> haptics.setBoundaryBuzz((call.arguments as Int) < 0)
                "region" -> haptics.pulseRegion(
                    requireNotNull(call.argument<Int>("cadenceMs")),
                    requireNotNull(call.argument<Int>("amplitude")),
                )
                "test" -> haptics.testMotor()
                else -> {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
            }
            result.success(null)
        }
    }

    private fun startSpeechRecognition(result: MethodChannel.Result) {
        if (pendingSpeechResult != null) {
            result.error("SPEECH_BUSY", null, null)
            return
        }
        pendingSpeechResult = result
        try {
            startActivityForResult(
                Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                    .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                    .putExtra(RecognizerIntent.EXTRA_PROMPT, "Which diagram would you like to explore?")
                    .putExtra(RecognizerIntent.EXTRA_LANGUAGE, "en")
                    .putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1),
                SPEECH_REQUEST_CODE,
            )
        } catch (error: ActivityNotFoundException) {
            pendingSpeechResult = null
            result.error("SPEECH_UNAVAILABLE", null, null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != SPEECH_REQUEST_CODE) return

        val pending = pendingSpeechResult
        pendingSpeechResult = null
        val text = if (resultCode == RESULT_OK) {
            data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull()
        } else null
        pending?.success(text)
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (!hasFocus) haptics.cancel()
    }

    override fun onPause() {
        haptics.cancel()
        super.onPause()
    }
}
