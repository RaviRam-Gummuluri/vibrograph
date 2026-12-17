package org.vibrograph.vibrograph

import android.util.Log
import android.app.Service
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.Message
import android.os.Messenger
import com.google.ai.edge.litertlm.Backend
import com.google.ai.edge.litertlm.Content
import com.google.ai.edge.litertlm.Contents
import com.google.ai.edge.litertlm.ConversationConfig
import com.google.ai.edge.litertlm.Engine
import com.google.ai.edge.litertlm.EngineConfig
import com.google.ai.edge.litertlm.SamplerConfig
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest

private const val MODEL_SIZE = 406896640L
private const val TAG = "VibroGraphVision"
private const val INFER = 1
private const val MODEL_SHA = "18cb1f93cf35cc8a7c3ea47a9854bacecccf2e80cca574e49e6da1bbd940fcec"
private const val MODEL_URL =
    "https://huggingface.co/litert-community/LFM2.5-VL-450M/resolve/" +
        "4c0f50f6aa2c710ed8aa0a7c7c5690e2ee6acfeb/LFM2.5-VL-450M_int4_fixB.litertlm"

internal fun MainActivity.registerVisionLabels(messenger: BinaryMessenger) {
    val model = File(noBackupFilesDir, "lfm-vision-$MODEL_SHA.litertlm")
    MethodChannel(messenger, "vibrograph/vision").setMethodCallHandler { call, result ->
        when (call.method) {
            "status" -> result.success(if (model.length() == MODEL_SIZE) "ready" else "missing")
            "download" -> runVisionTask(call.method, result) {
                if (model.length() != MODEL_SIZE) downloadModel(model)
                true
            }
            "identify" -> {
                val image = requireNotNull(call.argument<ByteArray>("image"))
                val prompt = requireNotNull(call.argument<String>("prompt"))
                requestInference(image, prompt, result)
            }
            else -> result.notImplemented()
        }
    }
}

private fun MainActivity.requestInference(
    image: ByteArray,
    prompt: String,
    result: MethodChannel.Result,
) {
    val main = Handler(Looper.getMainLooper())
    val owner = applicationContext
    var bound = false
    var finished = false
    lateinit var connection: ServiceConnection
    lateinit var timeout: Runnable
    fun finish(text: String?, error: String) {
        if (finished) return
        finished = true
        main.removeCallbacks(timeout)
        if (bound) owner.unbindService(connection)
        if (text != null) result.success(text)
        else result.error("VISION_UNAVAILABLE", error, null)
    }
    timeout = Runnable { finish(null, "Vision inference took too long.") }
    val reply = Messenger(Handler(Looper.getMainLooper()) { message ->
        finish(message.data.getString("answer"), "Vision inference failed.")
        true
    })
    connection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName, binder: IBinder) {
            if (finished) return
            try {
                Messenger(binder).send(Message.obtain(null, INFER).apply {
                    replyTo = reply
                    data = Bundle().apply {
                        putByteArray("image", image)
                        putString("prompt", prompt)
                    }
                })
            } catch (error: android.os.RemoteException) {
                finish(null, "The vision worker stopped.")
            }
        }

        override fun onServiceDisconnected(name: ComponentName) {
            finish(null, "The vision worker stopped.")
        }

        override fun onBindingDied(name: ComponentName) {
            finish(null, "The vision worker stopped.")
        }
    }
    bound = owner.bindService(Intent(owner, VisionWorker::class.java), connection, Context.BIND_AUTO_CREATE)
    if (bound) main.postDelayed(timeout, 90_000)
    else finish(null, "The vision worker could not start.")
}

class VisionWorker : Service() {
    private val messenger = Messenger(Handler(Looper.getMainLooper()) { request ->
        if (request.what != INFER) return@Handler false
        val data = request.data
        val reply = request.replyTo
        Thread {
            val answer = try {
                val model = File(noBackupFilesDir, "lfm-vision-$MODEL_SHA.litertlm")
                identify(model, requireNotNull(data.getByteArray("image")),
                    requireNotNull(data.getString("prompt")))
            } catch (error: Exception) {
                Log.e(TAG, "Vision inference failed", error)
                null
            } catch (error: LinkageError) {
                Log.e(TAG, "Unable to load LiteRT", error)
                null
            }
            try {
                reply.send(Message.obtain(null, INFER).apply {
                    this.data = Bundle().apply { putString("answer", answer) }
                })
            } catch (_: android.os.RemoteException) {
                Log.i(TAG, "Vision request was closed")
            }
        }.start()
        true
    })

    override fun onBind(intent: Intent): IBinder = messenger.binder
}

private fun MainActivity.runVisionTask(
    operation: String,
    result: MethodChannel.Result,
    task: () -> Any,
) {
    Thread {
        Log.i(TAG, "$operation started")
        try {
            val value = task()
            Log.i(TAG, "$operation completed")
            runOnUiThread { result.success(value) }
        } catch (error: Exception) {
            Log.e(TAG, "$operation failed (${error.javaClass.simpleName})")
            runOnUiThread { result.error("VISION_FAILED", error.message, null) }
        } catch (error: LinkageError) {
            Log.e(TAG, "$operation could not load the runtime", error)
            runOnUiThread { result.error("VISION_UNAVAILABLE", error.message, null) }
        }
    }.start()
}

private fun downloadModel(model: File) {
    if (model.parentFile!!.usableSpace < MODEL_SIZE + 64 * 1024 * 1024) {
        throw IOException("Free up space for the 407 MB model and try again.")
    }
    val partial = File.createTempFile("lfm-download-", ".part", model.parentFile)
    try {
        val digest = MessageDigest.getInstance("SHA-256")
        var size = 0L
        val connection = URL(MODEL_URL).openConnection() as HttpURLConnection
        try {
            connection.connectTimeout = 20000
            connection.readTimeout = 30000
            connection.inputStream.buffered().use { input ->
                partial.outputStream().buffered().use { output ->
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        val count = input.read(buffer)
                        if (count < 0) break
                        size += count
                        if (size > MODEL_SIZE) throw IOException("Unexpected model size.")
                        digest.update(buffer, 0, count)
                        output.write(buffer, 0, count)
                    }
                }
            }
        } finally {
            connection.disconnect()
        }
        val hash = digest.digest().joinToString("") { "%02x".format(it) }
        if (size != MODEL_SIZE || hash != MODEL_SHA || !partial.renameTo(model)) {
            throw IOException("The model download could not be verified.")
        }
    } finally {
        partial.delete()
    }
}

private fun identify(model: File, image: ByteArray, prompt: String): String {
    check(model.length() == MODEL_SIZE)
    val config = EngineConfig(
        modelPath = model.absolutePath,
        backend = Backend.CPU(),
        visionBackend = Backend.CPU(),
        maxNumTokens = 2048,
    )
    return Engine(config).use { engine ->
        Log.i(TAG, "Initializing LiteRT engine")
        engine.initialize()
        Log.i(TAG, "LiteRT engine initialized")
        val conversationConfig = ConversationConfig(
            maxOutputToken = 640,
            samplerConfig = SamplerConfig(topK = 1, topP = 1.0, temperature = 0.0),
        )
        engine.createConversation(conversationConfig).use { conversation ->
            Log.i(TAG, "Starting image inference")
            conversation.sendMessage(
                Contents.of(Content.ImageBytes(image), Content.Text(prompt)),
            ).toString()
        }
    }
}
