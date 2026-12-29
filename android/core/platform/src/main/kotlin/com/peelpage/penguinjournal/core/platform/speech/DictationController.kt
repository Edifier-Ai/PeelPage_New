package com.peelpage.penguinjournal.core.platform.speech

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import androidx.core.content.ContextCompat
import com.peelpage.penguinjournal.core.designsystem.feedback.SoundPlayer
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

class DictationController(private val context: Context) {
    private val appContext = context.applicationContext
    private var recognizer: SpeechRecognizer? = null

    private val _isListening = MutableStateFlow(false)
    val isListening: StateFlow<Boolean> = _isListening.asStateFlow()

    private val _partialTranscript = MutableStateFlow("")
    val partialTranscript: StateFlow<String> = _partialTranscript.asStateFlow()

    private val _isOnDeviceRecognition = MutableStateFlow(true)
    val isOnDeviceRecognition: StateFlow<Boolean> = _isOnDeviceRecognition.asStateFlow()

    fun hasRecordAudioPermission(): Boolean =
        ContextCompat.checkSelfPermission(appContext, Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED

    fun startDictation(
        languageTag: String,
        onFinalResult: (String) -> Unit,
        onErrorKey: (String) -> Unit
    ) {
        if (!appContext.packageManager.hasSystemFeature(PackageManager.FEATURE_MICROPHONE)) {
            onErrorKey("editor.dictation.noMic")
            return
        }
        if (!hasRecordAudioPermission()) {
            onErrorKey("editor.dictation.denied")
            return
        }

        val onDeviceSupported = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            SpeechRecognizer.isOnDeviceRecognitionAvailable(appContext)
        val regularSupported = SpeechRecognizer.isRecognitionAvailable(appContext)
        if (!onDeviceSupported && !regularSupported) {
            onErrorKey("editor.dictation.unavailable")
            return
        }

        stopDictation()
        SoundPlayer.pauseForDictation()

        val sr = runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && onDeviceSupported) {
                SpeechRecognizer.createOnDeviceSpeechRecognizer(appContext)
            } else {
                SpeechRecognizer.createSpeechRecognizer(appContext)
            }
        }.getOrNull()

        if (sr == null) {
            SoundPlayer.resumeAfterDictation()
            onErrorKey("editor.dictation.unavailable")
            return
        }

        recognizer = sr
        _isOnDeviceRecognition.value = onDeviceSupported
        _partialTranscript.value = ""
        _isListening.value = true

        sr.setRecognitionListener(object : RecognitionListener {
            override fun onReadyForSpeech(params: Bundle?) = Unit
            override fun onBeginningOfSpeech() = Unit
            override fun onRmsChanged(rmsdB: Float) = Unit
            override fun onBufferReceived(buffer: ByteArray?) = Unit
            override fun onEndOfSpeech() = Unit
            override fun onEvent(eventType: Int, params: Bundle?) = Unit

            override fun onPartialResults(partialResults: Bundle?) {
                val text = partialResults
                    ?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                    ?.firstOrNull()
                    .orEmpty()
                if (text.isNotBlank()) {
                    _partialTranscript.value = text
                }
            }

            override fun onResults(results: Bundle?) {
                val text = results
                    ?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                    ?.firstOrNull()
                    ?.takeIf { it.isNotBlank() }
                    ?: _partialTranscript.value
                cleanupRecognizer()
                if (text.isNotBlank()) {
                    onFinalResult(text)
                }
            }

            override fun onError(error: Int) {
                val partial = _partialTranscript.value
                cleanupRecognizer()
                if (partial.isNotBlank()) {
                    onFinalResult(partial)
                } else {
                    val errKey = when (error) {
                        SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "editor.dictation.denied"
                        SpeechRecognizer.ERROR_AUDIO -> "editor.dictation.noMic"
                        else -> "editor.dictation.interrupted"
                    }
                    onErrorKey(errKey)
                }
            }
        })

        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, languageTag)
            putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
            putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
        }
        runCatching { sr.startListening(intent) }.onFailure {
            cleanupRecognizer()
            onErrorKey("editor.dictation.unavailable")
        }
    }

    fun stopDictation() {
        runCatching { recognizer?.stopListening() }
        cleanupRecognizer()
    }

    private fun cleanupRecognizer() {
        _isListening.value = false
        _partialTranscript.value = ""
        runCatching { recognizer?.destroy() }
        recognizer = null
        SoundPlayer.resumeAfterDictation()
    }
}
