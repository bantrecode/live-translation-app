package com.example.live_translation

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioPlaybackCaptureConfiguration
import android.media.AudioRecord
import android.media.projection.MediaProjection
import android.os.Build
import androidx.annotation.NonNull
import com.google.mlkit.common.model.DownloadConditions
import com.google.mlkit.nl.translate.TranslateLanguage
import com.google.mlkit.nl.translate.Translation
import com.google.mlkit.nl.translate.Translator
import com.google.mlkit.nl.translate.TranslatorOptions
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.ConcurrentHashMap

class MainActivity : FlutterActivity() {
    private val TRANSLATION_CHANNEL = "lt/mlkit_translation"
    private val AUDIO_CAPTURE_CHANNEL = "lt/android_audio"

    private val translators = ConcurrentHashMap<String, Translator>()

    // Audio Playback Capture (Android 10+)
    private var playbackAudioRecord: AudioRecord? = null
    private var isCapturingPlayback = false
    private val playbackBuffer = ByteArrayOutputStream()

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // 1. Google ML Kit On-Device Translation Channel
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, TRANSLATION_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "downloadModelIfNeeded" -> {
                    val from = call.argument<String>("from") ?: "en"
                    val to = call.argument<String>("to") ?: "vi"
                    val translator = getOrCreateTranslator(from, to)
                    val conditions = DownloadConditions.Builder().build()
                    translator.downloadModelIfNeeded(conditions)
                        .addOnSuccessListener { result.success(true) }
                        .addOnFailureListener { e -> result.error("MODEL_DOWNLOAD_ERROR", e.localizedMessage, null) }
                }
                "translate" -> {
                    val text = call.argument<String>("text") ?: ""
                    val from = call.argument<String>("from") ?: "en"
                    val to = call.argument<String>("to") ?: "vi"
                    if (text.isEmpty()) {
                        result.success("")
                        return@setMethodCallHandler
                    }
                    val translator = getOrCreateTranslator(from, to)
                    translator.translate(text)
                        .addOnSuccessListener { translatedText -> result.success(translatedText) }
                        .addOnFailureListener { e -> result.error("TRANSLATION_ERROR", e.localizedMessage, null) }
                }
                else -> result.notImplemented()
            }
        }

        // 2. Native System Audio Playback Capture Channel (Android 10+ AudioPlaybackCapture)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, AUDIO_CAPTURE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "isSupported" -> {
                    result.success(Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q)
                }
                "readPlayback" -> {
                    synchronized(playbackBuffer) {
                        val bytes = playbackBuffer.toByteArray()
                        playbackBuffer.reset()
                        result.success(bytes)
                    }
                }
                "stopPlayback" -> {
                    stopPlaybackCapture()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun getOrCreateTranslator(from: String, to: String): Translator {
        val key = "${from}_${to}"
        return translators.computeIfAbsent(key) {
            val sourceLang = when (from.lowercase()) {
                "vi" -> TranslateLanguage.VIETNAMESE
                "en" -> TranslateLanguage.ENGLISH
                else -> TranslateLanguage.ENGLISH
            }
            val targetLang = when (to.lowercase()) {
                "vi" -> TranslateLanguage.VIETNAMESE
                "en" -> TranslateLanguage.ENGLISH
                else -> TranslateLanguage.VIETNAMESE
            }

            val options = TranslatorOptions.Builder()
                .setSourceLanguage(sourceLang)
                .setTargetLanguage(targetLang)
                .build()
            Translation.getClient(options)
        }
    }

    private fun stopPlaybackCapture() {
        isCapturingPlayback = false
        try {
            playbackAudioRecord?.stop()
            playbackAudioRecord?.release()
        } catch (_: Exception) {}
        playbackAudioRecord = null
    }

    override fun onDestroy() {
        super.onDestroy()
        stopPlaybackCapture()
        for (translator in translators.values) {
            try {
                translator.close()
            } catch (_: Exception) {}
        }
        translators.clear()
    }
}
