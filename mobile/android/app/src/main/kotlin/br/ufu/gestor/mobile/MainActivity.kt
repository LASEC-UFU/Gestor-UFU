package br.ufu.gestor.mobile

import android.os.Bundle
import android.content.Intent
import android.content.ActivityNotFoundException
import android.net.Uri
import android.speech.tts.TextToSpeech
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

class MainActivity : FlutterFragmentActivity(), TextToSpeech.OnInitListener {
    private var updateInstaller: UpdateInstaller? = null
    private var passwordDeriver: LocalPasswordDeriver? = null
    private val channelName = "br.ufu.gestor.mobile/tts"
    private var textToSpeech: TextToSpeech? = null
    private var ttsReady = false
    private var pendingSpeech: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        updateInstaller = UpdateInstaller(this, flutterEngine)
        passwordDeriver = LocalPasswordDeriver(flutterEngine)
        YggTransportHostApi.setUp(flutterEngine.dartExecutor.binaryMessenger, YggBridge(flutterEngine.dartExecutor.binaryMessenger))
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "br.ufu.gestor.mobile/external-links")
            .setMethodCallHandler { call, result ->
                if (call.method != "open") {
                    result.notImplemented()
                } else {
                    val uri = call.argument<String>("url")?.let { Uri.parse(it) }
                    if (uri == null || uri.scheme !in listOf("https", "http") ||
                        uri.host.isNullOrBlank() || !uri.userInfo.isNullOrEmpty()) {
                        result.success(false)
                    } else {
                        try {
                            startActivity(Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE))
                            result.success(true)
                        } catch (_: ActivityNotFoundException) {
                            result.success(false)
                        } catch (_: SecurityException) {
                            result.success(false)
                        }
                    }
                }
            }
        textToSpeech = TextToSpeech(this, this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "speak" -> {
                        val text = call.argument<String>("text")?.trim().orEmpty()
                        if (text.isEmpty()) {
                            result.success(false)
                        } else if (ttsReady) {
                            result.success(speak(text))
                        } else {
                            pendingSpeech = text
                            result.success(true)
                        }
                    }
                    "stop" -> {
                        pendingSpeech = null
                        textToSpeech?.stop()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onInit(status: Int) {
        val engine = textToSpeech ?: return
        ttsReady = status == TextToSpeech.SUCCESS
        if (!ttsReady) return
        var languageStatus = engine.setLanguage(Locale("pt", "BR"))
        if (languageStatus == TextToSpeech.LANG_MISSING_DATA ||
            languageStatus == TextToSpeech.LANG_NOT_SUPPORTED) {
            languageStatus = engine.setLanguage(Locale("pt"))
        }
        if (languageStatus == TextToSpeech.LANG_MISSING_DATA ||
            languageStatus == TextToSpeech.LANG_NOT_SUPPORTED) {
            ttsReady = false
            return
        }
        engine.setSpeechRate(1.0f)
        pendingSpeech?.let { speak(it) }
        pendingSpeech = null
    }

    private fun speak(text: String): Boolean {
        val engine = textToSpeech ?: return false
        val remaining = text.trim()
        if (remaining.isEmpty()) return false
        val chunks = mutableListOf<String>()
        var start = 0
        while (remaining.length - start > 3000) {
            val limit = start + 3000
            val sentenceBreak = remaining.lastIndexOfAny(
                charArrayOf('.', '!', '?', ';', '\n'),
                limit
            )
            val wordBreak = remaining.lastIndexOf(' ', limit)
            val end = if (sentenceBreak > start + 1000) {
                sentenceBreak + 1
            } else if (wordBreak > start) {
                wordBreak
            } else {
                limit
            }
            chunks.add(remaining.substring(start, end).trim())
            start = end
            while (start < remaining.length && remaining[start].isWhitespace()) start++
        }
        chunks.add(remaining.substring(start).trim())
        return chunks.withIndex().all { (index, chunk) ->
            engine.speak(
                chunk,
                if (index == 0) TextToSpeech.QUEUE_FLUSH else TextToSpeech.QUEUE_ADD,
                Bundle(),
                "gestor-ufu-response-$index"
            ) == TextToSpeech.SUCCESS
        }
    }

    override fun onDestroy() {
        updateInstaller?.dispose()
        passwordDeriver?.dispose()
        textToSpeech?.stop()
        textToSpeech?.shutdown()
        textToSpeech = null
        super.onDestroy()
    }
}
