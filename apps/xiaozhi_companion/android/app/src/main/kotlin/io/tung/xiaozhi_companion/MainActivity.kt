package io.tung.xiaozhi_companion

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import android.media.AudioManager

class MainActivity : FlutterActivity() {
    private var audio: CompanionAudio? = null
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        volumeControlStream = AudioManager.STREAM_MUSIC
        audio = CompanionAudio(this, flutterEngine.dartExecutor.binaryMessenger)
    }
    override fun onPause() {
        audio?.stopCapture()
        audio?.flushCurrent()
        super.onPause()
    }
    override fun onDestroy() {
        audio?.close()
        super.onDestroy()
    }
}
