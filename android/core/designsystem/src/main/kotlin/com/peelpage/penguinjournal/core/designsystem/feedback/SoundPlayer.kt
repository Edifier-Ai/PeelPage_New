package com.peelpage.penguinjournal.core.designsystem.feedback

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.media.SoundPool
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.sin
import kotlin.random.Random

enum class EditorSFX(val assetFile: String?, val defaultVolume: Float) {
    PAGE_PEEL("sfx_page_peel.wav", 0.62f),
    STICKER_PEEL(null, 0.54f),
    STICKER_DROP("sfx_sticker_drop.wav", 0.68f),
    GACHA_TICK("sfx_gacha_tick.wav", 0.58f),
    STAMP("sfx_stamp.wav", 0.78f),
    FISH_MUNCH("sfx_fish_munch.wav", 0.72f),
    SNACK_CRUNCH(null, 0.68f),
    PENGUIN_CHIRP(null, 0.56f),
    CHIME("sfx_chime.wav", 0.70f),
    FISH_CHIME("sfx_chime.wav", 0.70f)
}

enum class AmbientTrack(val id: String, val titleKey: String) {
    FIREPLACE("fireplace", "editor.sound.fireplace"),
    SNOWFALL("snowfall", "editor.sound.snowfall"),
    PENCIL("pencil", "editor.sound.pencil"),
    GLACIER_WIND("glacierWind", "editor.sound.glacier"),
    CAFE("cafe", "editor.sound.cafe")
}

object SoundPlayer {
    private const val PREFS_NAME = "peel.audio.prefs"
    private const val KEY_SFX_ENABLED = "peel.sfx.enabled"
    private const val SAMPLE_RATE = 22050
    internal const val SFX_AUDIO_USAGE = AudioAttributes.USAGE_GAME
    internal const val SFX_MASTER_GAIN = 0.40f
    private const val FALLBACK_SFX_BASE_VOLUME = 0.65f
    private const val PROCEDURAL_CACHE_DIR = "procedural_sfx_v2"
    private const val LEGACY_PROCEDURAL_CACHE_DIR = "procedural_sfx"
    private const val AMBIENT_VOLUME = 0.34f
    private const val AMBIENT_DUCK_VOLUME = 0.12f

    // Route game SFX to STREAM_MUSIC so volume tracks the media volume slider instead of system/ring volume.
    internal fun buildSfxAudioAttributes(): AudioAttributes = AudioAttributes.Builder()
        .setUsage(SFX_AUDIO_USAGE)
        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
        .build()

    internal fun effectiveSfxVolume(baseVolume: Float): Float =
        (baseVolume * SFX_MASTER_GAIN).coerceIn(0.05f, 1.0f)

    internal fun effectiveSfxVolume(sfx: EditorSFX): Float =
        effectiveSfxVolume(sfx.defaultVolume)

    private enum class AmbientFocusState {
        GAINED,
        DUCKED,
        PAUSED_TRANSIENT
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val ambientLock = Any()
    private val sfxLock = Any()

    @Volatile
    private var initialized = false

    @Volatile
    private var audioManager: AudioManager? = null

    @Volatile
    private var soundPool: SoundPool? = null

    private val soundIds = ConcurrentHashMap<EditorSFX, Int>()
    private val sfxBySampleId = ConcurrentHashMap<Int, EditorSFX>()
    private val loadedSoundIds = HashSet<Int>()
    private val pendingPlaySampleIds = HashSet<Int>()

    private val _sfxEnabled = MutableStateFlow(true)
    val sfxEnabled: StateFlow<Boolean> = _sfxEnabled.asStateFlow()

    private val _activeAmbient = MutableStateFlow<AmbientTrack?>(null)
    val activeAmbient: StateFlow<AmbientTrack?> = _activeAmbient.asStateFlow()

    @Volatile
    var isQuietMode: Boolean = false
        set(value) {
            field = value
            if (value) stopAmbient()
        }

    private var ambientJob: Job? = null
    private var ambientAudioTrack: AudioTrack? = null
    private var activeFocusRequest: AudioFocusRequest? = null
    private var pausedAmbientForDictation: AmbientTrack? = null
    private var ambientFocusState: AmbientFocusState = AmbientFocusState.GAINED
    private var ambientSessionSeq: Long = 0L

    private val audioFocusChangeListener = AudioManager.OnAudioFocusChangeListener { focusChange ->
        when (focusChange) {
            AudioManager.AUDIOFOCUS_LOSS -> stopAmbient()
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> synchronized(ambientLock) {
                ambientFocusState = AmbientFocusState.PAUSED_TRANSIENT
                runCatching { ambientAudioTrack?.pause() }
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> synchronized(ambientLock) {
                ambientFocusState = AmbientFocusState.DUCKED
                runCatching { ambientAudioTrack?.setVolume(AMBIENT_DUCK_VOLUME) }
            }
            AudioManager.AUDIOFOCUS_GAIN -> synchronized(ambientLock) {
                ambientFocusState = AmbientFocusState.GAINED
                if (_activeAmbient.value != null && !isQuietMode) {
                    runCatching {
                        ambientAudioTrack?.setVolume(AMBIENT_VOLUME)
                        ambientAudioTrack?.play()
                    }
                }
            }
        }
    }

    fun initialize(context: Context) {
        if (initialized) return
        synchronized(this) {
            if (initialized) return
            val appCtx = context.applicationContext
            audioManager = appCtx.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            val prefs = appCtx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            _sfxEnabled.value = prefs.getBoolean(KEY_SFX_ENABLED, true)

            val attrs = buildSfxAudioAttributes()
            val pool = SoundPool.Builder()
                .setMaxStreams(8)
                .setAudioAttributes(attrs)
                .build()
            pool.setOnLoadCompleteListener { sp, sampleId, status ->
                val volumeToPlay: Float? = synchronized(sfxLock) {
                    if (status != 0) {
                        pendingPlaySampleIds.remove(sampleId)
                        null
                    } else {
                        loadedSoundIds.add(sampleId)
                        if (pendingPlaySampleIds.remove(sampleId) && !isQuietMode && _sfxEnabled.value) {
                            val baseVolume = sfxBySampleId[sampleId]?.defaultVolume ?: FALLBACK_SFX_BASE_VOLUME
                            effectiveSfxVolume(baseVolume)
                        } else {
                            null
                        }
                    }
                }
                if (volumeToPlay != null) {
                    sp.play(sampleId, volumeToPlay, volumeToPlay, 1, 0, 1.0f)
                }
            }
            soundPool = pool
            initialized = true

            scope.launch {
                preloadSounds(appCtx, pool)
            }
        }
    }

    fun setSfxEnabled(context: Context, enabled: Boolean) {
        _sfxEnabled.value = enabled
        context.applicationContext
            .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_SFX_ENABLED, enabled)
            .apply()
    }

    fun play(sfx: EditorSFX) {
        if (isQuietMode || !_sfxEnabled.value) return
        val pool = soundPool ?: return
        val id = soundIds[sfx] ?: return
        val shouldPlayNow = synchronized(sfxLock) {
            if (loadedSoundIds.contains(id)) {
                true
            } else {
                pendingPlaySampleIds.add(id)
                false
            }
        }
        if (shouldPlayNow) {
            val vol = effectiveSfxVolume(sfx)
            pool.play(id, vol, vol, 1, 0, 1.0f)
        }
    }

    fun toggleAmbient(track: AmbientTrack) {
        if (isQuietMode) return
        if (_activeAmbient.value == track) {
            stopAmbient()
        } else {
            startAmbient(track)
        }
    }

    fun stopAmbient() {
        synchronized(ambientLock) {
            stopAmbientLocked()
        }
    }

    fun pauseForDictation() {
        synchronized(ambientLock) {
            val current = _activeAmbient.value ?: return
            pausedAmbientForDictation = current
            stopAmbientLocked()
        }
    }

    fun resumeAfterDictation() {
        val track = synchronized(ambientLock) {
            val pending = pausedAmbientForDictation
            pausedAmbientForDictation = null
            pending
        } ?: return
        if (!isQuietMode) {
            startAmbient(track)
        }
    }

    private fun startAmbient(track: AmbientTrack) {
        val ambientAttrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
            .build()

        synchronized(ambientLock) {
            stopAmbientLocked()
            if (!requestAmbientAudioFocusLocked(ambientAttrs)) {
                return
            }
            val sessionId = ++ambientSessionSeq
            ambientFocusState = AmbientFocusState.GAINED
            _activeAmbient.value = track
            ambientJob = scope.launch {
                val pcm = synthesizeAmbientLoop(track)
                if (!isActive || isQuietMode) return@launch

                val audioTrack = buildAmbientAudioTrack(ambientAttrs, pcm)
                if (audioTrack == null) {
                    clearFailedAmbientSession(sessionId)
                    return@launch
                }

                val trackToRelease = attachAmbientAudioTrack(sessionId, track, audioTrack, isActive)
                if (trackToRelease != null) {
                    releaseTrackSafely(trackToRelease)
                }
            }
        }
    }

    private fun buildAmbientAudioTrack(ambientAttrs: AudioAttributes, pcm: ShortArray): AudioTrack? {
        val format = AudioFormat.Builder()
            .setSampleRate(SAMPLE_RATE)
            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
            .setChannelMask(AudioFormat.CHANNEL_OUT_STEREO)
            .build()
        val byteBuffer = ByteBuffer.allocate(pcm.size * 2).order(ByteOrder.LITTLE_ENDIAN)
        for (s in pcm) byteBuffer.putShort(s)
        val bytes = byteBuffer.array()
        val totalFrames = pcm.size / 2
        val audioTrack = runCatching {
            AudioTrack.Builder()
                .setAudioAttributes(ambientAttrs)
                .setAudioFormat(format)
                .setTransferMode(AudioTrack.MODE_STATIC)
                .setBufferSizeInBytes(bytes.size)
                .build()
        }.getOrNull() ?: return null

        val prepared = runCatching {
            audioTrack.write(bytes, 0, bytes.size)
            audioTrack.setLoopPoints(0, totalFrames, -1)
            true
        }.getOrDefault(false)
        if (!prepared) {
            releaseTrackSafely(audioTrack)
            return null
        }
        return audioTrack
    }

    private fun clearFailedAmbientSession(sessionId: Long) {
        synchronized(ambientLock) {
            if (ambientSessionSeq == sessionId) {
                ambientAudioTrack = null
                _activeAmbient.value = null
                ambientJob = null
                ambientFocusState = AmbientFocusState.GAINED
                abandonAmbientAudioFocusLocked()
            }
        }
    }

    private fun attachAmbientAudioTrack(
        sessionId: Long,
        track: AmbientTrack,
        audioTrack: AudioTrack,
        jobActive: Boolean
    ): AudioTrack? = synchronized(ambientLock) {
        val stillCurrent = jobActive &&
            ambientSessionSeq == sessionId &&
            _activeAmbient.value == track &&
            !isQuietMode
        if (!stillCurrent) {
            return@synchronized audioTrack
        }
        val targetVolume = if (ambientFocusState == AmbientFocusState.DUCKED) {
            AMBIENT_DUCK_VOLUME
        } else {
            AMBIENT_VOLUME
        }
        val started = runCatching {
            audioTrack.setVolume(targetVolume)
            if (ambientFocusState != AmbientFocusState.PAUSED_TRANSIENT) {
                audioTrack.play()
            }
            true
        }.getOrDefault(false)

        if (started) {
            val previous = ambientAudioTrack
            ambientAudioTrack = audioTrack
            previous
        } else {
            ambientAudioTrack = null
            _activeAmbient.value = null
            ambientJob = null
            ambientFocusState = AmbientFocusState.GAINED
            abandonAmbientAudioFocusLocked()
            audioTrack
        }
    }

    private fun stopAmbientLocked() {
        ambientSessionSeq += 1
        _activeAmbient.value = null
        ambientFocusState = AmbientFocusState.GAINED
        ambientJob?.cancel()
        ambientJob = null
        releaseTrackSafely(ambientAudioTrack)
        ambientAudioTrack = null
        abandonAmbientAudioFocusLocked()
    }

    private fun requestAmbientAudioFocusLocked(attrs: AudioAttributes): Boolean {
        val mgr = audioManager ?: return true
        val focusReq = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
            .setAudioAttributes(attrs)
            .setWillPauseWhenDucked(false)
            .setOnAudioFocusChangeListener(audioFocusChangeListener)
            .build()
        val result = runCatching { mgr.requestAudioFocus(focusReq) }
            .getOrDefault(AudioManager.AUDIOFOCUS_REQUEST_GRANTED)
        return if (result == AudioManager.AUDIOFOCUS_REQUEST_GRANTED) {
            activeFocusRequest = focusReq
            true
        } else {
            false
        }
    }

    private fun abandonAmbientAudioFocusLocked() {
        val req = activeFocusRequest ?: return
        activeFocusRequest = null
        runCatching { audioManager?.abandonAudioFocusRequest(req) }
    }

    private fun releaseTrackSafely(track: AudioTrack?) {
        if (track == null) return
        runCatching { track.stop() }
        runCatching { track.release() }
    }

    private fun preloadSounds(context: Context, pool: SoundPool) {
        runCatching { File(context.cacheDir, LEGACY_PROCEDURAL_CACHE_DIR).deleteRecursively() }
        val procDir = File(context.cacheDir, PROCEDURAL_CACHE_DIR).apply { mkdirs() }
        for (sfx in EditorSFX.entries) {
            val assetName = sfx.assetFile
            if (assetName != null) {
                runCatching {
                    context.assets.openFd("sounds/$assetName").use { afd ->
                        synchronized(sfxLock) {
                            val sampleId = pool.load(afd, 1)
                            sfxBySampleId[sampleId] = sfx
                            soundIds[sfx] = sampleId
                        }
                    }
                }
            } else {
                val outFile = File(procDir, "${sfx.name.lowercase()}.wav")
                if (!outFile.exists()) {
                    val samples = synthesizeProceduralSfx(sfx)
                    outFile.writeBytes(encodeMonoWav(samples, SAMPLE_RATE))
                }
                runCatching {
                    synchronized(sfxLock) {
                        val sampleId = pool.load(outFile.absolutePath, 1)
                        sfxBySampleId[sampleId] = sfx
                        soundIds[sfx] = sampleId
                    }
                }
            }
        }
    }

    private fun synthesizeProceduralSfx(sfx: EditorSFX): ShortArray {
        val rng = Random(0x5045454C)
        return when (sfx) {
            EditorSFX.STICKER_PEEL -> {
                val count = (0.135 * SAMPLE_RATE).toInt()
                ShortArray(count) { i ->
                    val t = i.toDouble() / SAMPLE_RATE
                    val p = i.toDouble() / count
                    val env = sin(p * PI)
                    val freq = 340.0 + 240.0 * p
                    val tone = sin(2.0 * PI * freq * t) * 0.14
                    val noise = (rng.nextDouble(-1.0, 1.0)) * 0.22
                    ((tone + noise) * env * Short.MAX_VALUE * 0.45).toInt()
                        .coerceIn(-32767, 32767).toShort()
                }
            }
            EditorSFX.SNACK_CRUNCH -> {
                val count = (0.270 * SAMPLE_RATE).toInt()
                val bursts = listOf(0.004, 0.094, 0.182)
                ShortArray(count) { i ->
                    val t = i.toDouble() / SAMPLE_RATE
                    var amp = 0.0
                    for (b in bursts) {
                        val dt = t - b
                        if (dt in 0.0..0.068) {
                            amp += exp(-dt * 42.0) * rng.nextDouble(-1.0, 1.0)
                        }
                    }
                    (amp * 0.34 * Short.MAX_VALUE).toInt().coerceIn(-32767, 32767).toShort()
                }
            }
            EditorSFX.PENGUIN_CHIRP -> {
                val count = (0.210 * SAMPLE_RATE).toInt()
                var phase = 0.0
                ShortArray(count) { i ->
                    val p = i.toDouble() / count
                    val t = i.toDouble() / SAMPLE_RATE
                    val baseFreq = if (p < 0.55) {
                        510.0 + (735.0 - 510.0) * (p / 0.55)
                    } else {
                        735.0 + (645.0 - 735.0) * ((p - 0.55) / 0.45)
                    }
                    val vibrato = sin(2.0 * PI * 27.0 * t) * 16.0
                    phase += 2.0 * PI * (baseFreq + vibrato) / SAMPLE_RATE
                    val env = sin(p * PI)
                    (sin(phase) * env * 0.24 * Short.MAX_VALUE).toInt()
                        .coerceIn(-32767, 32767).toShort()
                }
            }
            else -> ShortArray(256)
        }
    }

    private fun synthesizeAmbientLoop(track: AmbientTrack): ShortArray {
        val mainFrames = SAMPLE_RATE * 6
        val crossFrames = (SAMPLE_RATE * 0.8).toInt()
        val rawFrames = mainFrames + crossFrames
        val left = DoubleArray(rawFrames)
        val right = DoubleArray(rawFrames)
        val rng = Random(track.ordinal * 997 + 42)
        var lpL = 0.0
        var lpR = 0.0

        for (i in 0 until rawFrames) {
            val t = i.toDouble() / SAMPLE_RATE
            val nL = rng.nextDouble(-1.0, 1.0)
            val nR = rng.nextDouble(-1.0, 1.0)
            when (track) {
                AmbientTrack.FIREPLACE -> {
                    lpL = lpL * 0.94 + nL * 0.06
                    lpR = lpR * 0.94 + nR * 0.06
                    val crackle = if (rng.nextDouble() < 0.0018) rng.nextDouble(0.2, 0.5) else 0.0
                    left[i] = lpL * 0.65 + crackle
                    right[i] = lpR * 0.65 + crackle * 0.8
                }
                AmbientTrack.SNOWFALL -> {
                    lpL = lpL * 0.90 + nL * 0.10
                    lpR = lpR * 0.90 + nR * 0.10
                    val chime = sin(2.0 * PI * 1760.0 * t) * exp(-((t % 2.0) * 6.0)) * 0.03
                    left[i] = lpL * 0.45 + chime
                    right[i] = lpR * 0.45 + chime
                }
                AmbientTrack.PENCIL -> {
                    val strokeEnv = (sin(2.0 * PI * t / 0.85) + 0.4).coerceIn(0.0, 1.0)
                    lpL = lpL * 0.65 + nL * 0.35
                    left[i] = (nL - lpL) * strokeEnv * 0.22
                    right[i] = (nR - lpL) * strokeEnv * 0.20
                }
                AmbientTrack.GLACIER_WIND -> {
                    val swell = 0.5 + 0.5 * sin(2.0 * PI * t / 6.0)
                    lpL = lpL * 0.96 + nL * 0.04
                    lpR = lpR * 0.96 + nR * 0.04
                    left[i] = lpL * (0.4 + 0.5 * swell)
                    right[i] = lpR * (0.4 + 0.5 * (1.0 - swell * 0.5))
                }
                AmbientTrack.CAFE -> {
                    lpL = lpL * 0.92 + nL * 0.08
                    lpR = lpR * 0.92 + nR * 0.08
                    val cup = sin(2.0 * PI * 1046.5 * t) * exp(-((t % 3.0) * 9.0)) * 0.04
                    left[i] = lpL * 0.50 + cup
                    right[i] = lpR * 0.50 + cup
                }
            }
        }

        val stereo = ShortArray(mainFrames * 2)
        for (i in 0 until mainFrames) {
            var l = left[i]
            var r = right[i]
            if (i < crossFrames) {
                val w = 0.5 - 0.5 * cos(PI * i.toDouble() / crossFrames)
                l = l * w + left[mainFrames + i] * (1.0 - w)
                r = r * w + right[mainFrames + i] * (1.0 - w)
            }
            stereo[i * 2] = (l * 0.55 * Short.MAX_VALUE).toInt().coerceIn(-32767, 32767).toShort()
            stereo[i * 2 + 1] = (r * 0.55 * Short.MAX_VALUE).toInt().coerceIn(-32767, 32767).toShort()
        }
        return stereo
    }

    private fun encodeMonoWav(samples: ShortArray, sampleRate: Int): ByteArray {
        val dataSize = samples.size * 2
        val bos = ByteArrayOutputStream(44 + dataSize)
        val header = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN).apply {
            put("RIFF".toByteArray())
            putInt(36 + dataSize)
            put("WAVE".toByteArray())
            put("fmt ".toByteArray())
            putInt(16)
            putShort(1)
            putShort(1)
            putInt(sampleRate)
            putInt(sampleRate * 2)
            putShort(2)
            putShort(16)
            put("data".toByteArray())
            putInt(dataSize)
        }
        bos.write(header.array())
        val body = ByteBuffer.allocate(dataSize).order(ByteOrder.LITTLE_ENDIAN)
        for (s in samples) body.putShort(s)
        bos.write(body.array())
        return bos.toByteArray()
    }
}
