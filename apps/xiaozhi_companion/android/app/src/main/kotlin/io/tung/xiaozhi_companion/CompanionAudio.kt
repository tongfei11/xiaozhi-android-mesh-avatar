package io.tung.xiaozhi_companion

import android.content.Context
import android.media.*
import android.media.audiofx.AcousticEchoCanceler
import android.media.audiofx.NoiseSuppressor
import android.os.Handler
import android.os.Looper
import com.konovalov.vad.webrtc.VadWebRTC
import com.konovalov.vad.webrtc.config.FrameSize
import com.konovalov.vad.webrtc.config.Mode
import com.konovalov.vad.webrtc.config.SampleRate
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.ArrayDeque
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.sqrt

/** PCM capture after platform AEC/NS, WebRTC speech classification, and streaming
 * playback. Lip levels follow playbackHeadPosition rather than network arrivals. */
class CompanionAudio(context: Context, messenger: BinaryMessenger) : AutoCloseable {
    private val manager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val main = Handler(Looper.getMainLooper())
    private val playback = Executors.newSingleThreadExecutor()
    private val clock = Executors.newSingleThreadScheduledExecutor()
    private val methods = MethodChannel(messenger, "xiaozhi/audio")
    private val events = EventChannel(messenger, "xiaozhi/audio-events")
    private var sink: EventChannel.EventSink? = null
    private var recorder: AudioRecord? = null
    private var aec: AcousticEchoCanceler? = null
    private var suppressor: NoiseSuppressor? = null
    @Volatile private var capture = false
    private var captureThread: Thread? = null
    private var track: AudioTrack? = null
    private var sampleRate = 16000
    private val generation = AtomicInteger(0)
    private val pendingSamples = AtomicInteger(0)
    private val lock = Any()
    private data class Cue(val end: Long, val rms: Double)
    private val cues = ArrayDeque<Cue>()
    private var written = 0L
    private var bufferedSince = 0L
    private var lastBufferLog = 0L
    private var lastPlaying = false
    private var meterTask: ScheduledFuture<*>? = null
    private var focus: AudioFocusRequest? = null
    private var legacyFocus: AudioManager.OnAudioFocusChangeListener? = null
    private var previousMode = manager.mode
    private var previousSpeaker = manager.isSpeakerphoneOn

    init {
        events.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, value: EventChannel.EventSink?) { sink = value }
            override fun onCancel(arguments: Any?) { sink = null }
        })
        methods.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "getVolume" -> result.success(mediaVolume())
                    "setVolume" -> {
                        val max = manager.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                        manager.setStreamVolume(AudioManager.STREAM_MUSIC,
                            (call.argument<Int>("value") ?: 0).coerceIn(0, max), 0)
                        result.success(mediaVolume())
                    }
                    "configure" -> { configure(call.argument<Int>("sampleRate") ?: 16000); result.success(null) }
                    "start" -> result.success(startCapture())
                    "stop" -> { stopCapture(); result.success(null) }
                    "play" -> {
                        val bytes = call.argument<ByteArray>("pcm") ?: error("Missing PCM")
                        enqueue(bytes, call.argument<Int>("generation") ?: 0)
                        result.success(null)
                    }
                    "flush" -> { flush(call.argument<Int>("generation")); result.success(null) }
                    "release" -> { stopCapture(); releaseOutput(); result.success(null) }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                if (call.method == "start") stopCapture()
                if (call.method == "configure") releaseOutput()
                result.error("audio", e.message ?: "音频设备不可用", null)
            }
        }
    }
    private fun emit(value: Map<String, Any>) { main.post { sink?.success(value) } }
    private fun mediaVolume(): Map<String, Any> = mapOf(
        "value" to manager.getStreamVolume(AudioManager.STREAM_MUSIC),
        "max" to manager.getStreamMaxVolume(AudioManager.STREAM_MUSIC),
        "fixed" to manager.isVolumeFixed)
    private fun configure(rate: Int) {
        require(rate in listOf(8000, 12000, 16000, 24000, 48000))
        releaseOutput()
        sampleRate = rate
        previousMode = manager.mode
        previousSpeaker = manager.isSpeakerphoneOn
        manager.mode = AudioManager.MODE_IN_COMMUNICATION
        manager.isSpeakerphoneOn = true
        val attributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build()
        val listener = AudioManager.OnAudioFocusChangeListener { change ->
            if (change < 0) { stopCapture(); flush(); emit(mapOf("type" to "interruption")) }
        }
        if (android.os.Build.VERSION.SDK_INT >= 26) {
            focus = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
                .setAudioAttributes(attributes).setOnAudioFocusChangeListener(listener).build()
            check(manager.requestAudioFocus(focus!!) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED) { "无法获取音频焦点" }
        } else {
            legacyFocus = listener
            @Suppress("DEPRECATION")
            check(manager.requestAudioFocus(listener, AudioManager.STREAM_MUSIC,
                AudioManager.AUDIOFOCUS_GAIN_TRANSIENT) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED)
        }
        val min = AudioTrack.getMinBufferSize(rate, AudioFormat.CHANNEL_OUT_MONO, AudioFormat.ENCODING_PCM_16BIT)
        val output = AudioTrack.Builder().setAudioAttributes(attributes)
            .setAudioFormat(AudioFormat.Builder().setSampleRate(rate).setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                .setEncoding(AudioFormat.ENCODING_PCM_16BIT).build())
            .setBufferSizeInBytes(maxOf(min, rate * 2 * 300 / 1000))
            .setTransferMode(AudioTrack.MODE_STREAM).build()
        check(output.state == AudioTrack.STATE_INITIALIZED) { "扬声器初始化失败" }
        synchronized(lock) { track = output; written = 0; bufferedSince = 0; cues.clear() }
    }
    @Suppress("MissingPermission")
    private fun startCapture(): Map<String, Any> {
        if (capture) return mapOf("aec" to (aec?.enabled == true), "noiseSuppression" to (suppressor?.enabled == true))
        check(track != null) { "请先初始化音频" }
        val min = AudioRecord.getMinBufferSize(16000, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
        val input = AudioRecord(MediaRecorder.AudioSource.VOICE_COMMUNICATION, 16000,
            AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, maxOf(min, 640 * 8))
        check(input.state == AudioRecord.STATE_INITIALIZED) { "麦克风初始化失败" }
        recorder = input
        if (AcousticEchoCanceler.isAvailable()) aec = AcousticEchoCanceler.create(input.audioSessionId)?.apply { enabled = true }
        if (NoiseSuppressor.isAvailable()) suppressor = NoiseSuppressor.create(input.audioSessionId)?.apply { enabled = true }
        val vad = VadWebRTC(SampleRate.SAMPLE_RATE_16K, FrameSize.FRAME_SIZE_320, Mode.VERY_AGGRESSIVE)
        try { input.startRecording() } catch (e: Exception) { vad.close(); stopCapture(); throw e }
        capture = true
        captureThread = Thread({
            try {
                val chunk = ByteArray(1920)
                var chunkOffset = 0
                var speechFrames = 0
                while (capture) {
                    val frame = ByteArray(640)
                    var offset = 0
                    while (capture && offset < frame.size) {
                        val read = input.read(frame, offset, frame.size - offset, AudioRecord.READ_BLOCKING)
                        check(read > 0) { "麦克风读取失败" }; offset += read
                    }
                    if (!capture) break
                    frame.copyInto(chunk, chunkOffset); chunkOffset += frame.size
                    if (vad.isSpeech(frame)) speechFrames++
                    if (chunkOffset == chunk.size) {
                        val packet = chunk.copyOf()
                        emit(mapOf("type" to "capture", "pcm" to packet, "speech" to (speechFrames >= 2), "rms" to rms(packet), "p90" to p90(packet), "generation" to generation.get()))
                        chunkOffset = 0; speechFrames = 0
                    }
                }
            } catch (_: Exception) {
                if (capture) emit(mapOf("type" to "error", "message" to "麦克风读取失败，请重新开启"))
            } finally { vad.close() }
        }, "xiaozhi-capture").apply { start() }
        return mapOf("aec" to (aec?.enabled == true), "noiseSuppression" to (suppressor?.enabled == true))
    }
    fun stopCapture() {
        capture = false
        try { recorder?.stop() } catch (_: Exception) { }
        captureThread?.join(250); captureThread = null
        recorder?.release(); recorder = null
        aec?.release(); aec = null; suppressor?.release(); suppressor = null
    }
    private fun enqueue(bytes: ByteArray, epoch: Int) {
        if (epoch != generation.get()) return
        check(pendingSamples.get() + bytes.size / 2 <= sampleRate * 5) { "播放缓冲过长，请重试" }
        pendingSamples.addAndGet(bytes.size / 2)
        synchronized(lock) {
            if (meterTask == null) meterTask = clock.scheduleAtFixedRate({ tick() }, 0, 40, TimeUnit.MILLISECONDS)
        }
        playback.execute {
            try {
                if (epoch != generation.get()) return@execute
                val output = synchronized(lock) { track } ?: return@execute
                // Small chunks make a flush responsive even during a blocking write.
                var offset = 0
                while (offset < bytes.size && epoch == generation.get()) {
                    val count = minOf(sampleRate * 2 / 50, bytes.size - offset)
                    val n = synchronized(lock) {
                        if (epoch != generation.get()) return@execute
                        // Never hold the meter/flush lock through a blocking AudioTrack write.
                        val accepted = output.write(bytes, offset, count, AudioTrack.WRITE_NON_BLOCKING)
                        if (accepted > 0) {
                            if (bufferedSince == 0L) bufferedSince = android.os.SystemClock.elapsedRealtime()
                            written += accepted / 2
                            cues.add(Cue(written, rms(bytes.copyOfRange(offset, offset + accepted))))
                        }
                        accepted
                    }
                    if (n < 0) break
                    if (n == 0) { Thread.sleep(4); continue }
                    offset += n
                }
            } catch (_: Exception) { emit(mapOf("type" to "error", "message" to "音频播放失败")) }
            finally { pendingSamples.addAndGet(-bytes.size / 2) }
        }
    }
    fun flush(epoch: Int? = null) {
        generation.set(epoch ?: generation.get() + 1)
        synchronized(lock) {
            try { track?.pause(); track?.flush() } catch (_: Exception) { }
            cues.clear(); written = 0; bufferedSince = 0; lastPlaying = false
            meterTask?.cancel(false); meterTask = null
        }
        emit(mapOf("type" to "playback", "level" to 0.0, "playing" to false, "generation" to generation.get()))
    }
    fun flushCurrent() { flush(generation.get()) }
    private fun tick() {
        synchronized(lock) {
            val output = track ?: return
            try {
                val now = android.os.SystemClock.elapsedRealtime()
                val head = output.playbackHeadPosition.toLong() and 0xffffffffL
                if (output.playState != AudioTrack.PLAYSTATE_PLAYING) {
                    val buffered = (written - head).coerceAtLeast(0)
                    if (buffered > 0 && (buffered >= sampleRate * 120 / 1000 ||
                            (bufferedSince > 0 && now - bufferedSince >= 180))) output.play()
                    else return
                }
                if (now - lastBufferLog >= 2000) {
                    lastBufferLog = now
                    android.util.Log.i("CompanionAudio", "bufferMs=${(written-head).coerceAtLeast(0)*1000/sampleRate} underruns=${output.underrunCount} pending=${pendingSamples.get()}")
                }
                while (cues.isNotEmpty() && cues.first.end <= head) cues.removeFirst()
                val playing = cues.isNotEmpty() || pendingSamples.get() > 0
                if (!playing) {
                    output.pause(); bufferedSince = 0
                    meterTask?.cancel(false); meterTask = null
                    if (!lastPlaying) return
                }
                lastPlaying = playing
                emit(mapOf("type" to "playback", "level" to (cues.firstOrNull()?.rms ?: 0.0), "positionMs" to (minOf(head, written) * 1000.0 / sampleRate), "playing" to playing, "generation" to generation.get()))
            } catch (_: Exception) { }
        }
    }
    private fun p90(bytes: ByteArray): Double {
        if (bytes.size < 2) return 0.0
        val amplitudes = IntArray(bytes.size / 2) { i ->
            kotlin.math.abs(((bytes[i * 2].toInt() and 255) or (bytes[i * 2 + 1].toInt() shl 8)).toShort().toInt())
        }
        amplitudes.sort()
        return amplitudes[(kotlin.math.ceil(amplitudes.size * .9).toInt() - 1).coerceAtLeast(0)] / 32768.0
    }
    private fun rms(bytes: ByteArray): Double {
        if (bytes.isEmpty()) return 0.0
        var sum = 0.0
        for (i in 0 until bytes.size - 1 step 2) {
            val v = ((bytes[i].toInt() and 255) or (bytes[i + 1].toInt() shl 8)).toShort().toDouble() / 32768
            sum += v * v
        }
        return sqrt(sum / (bytes.size / 2))
    }
    private fun releaseOutput() {
        flush()
        synchronized(lock) { track?.release(); track = null }
        if (android.os.Build.VERSION.SDK_INT >= 26) focus?.let { manager.abandonAudioFocusRequest(it) }
        else legacyFocus?.let { @Suppress("DEPRECATION") manager.abandonAudioFocus(it) }
        legacyFocus = null
        focus = null; manager.mode = previousMode; manager.isSpeakerphoneOn = previousSpeaker
    }
    override fun close() {
        stopCapture(); releaseOutput(); clock.shutdownNow(); playback.shutdownNow()
        methods.setMethodCallHandler(null); events.setStreamHandler(null); sink = null
    }
}
