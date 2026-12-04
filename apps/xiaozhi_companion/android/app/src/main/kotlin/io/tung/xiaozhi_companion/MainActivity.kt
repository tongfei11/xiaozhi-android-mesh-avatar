package io.tung.xiaozhi_companion

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import android.media.AudioManager
import android.content.Context
import android.view.KeyEvent

class MainActivity : FlutterActivity() {
    private var audio: CompanionAudio? = null
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        volumeControlStream = AudioManager.STREAM_MUSIC
        audio = CompanionAudio(this, flutterEngine.dartExecutor.binaryMessenger)
    }
    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (event.keyCode == KeyEvent.KEYCODE_VOLUME_UP || event.keyCode == KeyEvent.KEYCODE_VOLUME_DOWN) {
            if (event.action == KeyEvent.ACTION_DOWN) {
                val manager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                val direction = if (event.keyCode == KeyEvent.KEYCODE_VOLUME_UP)
                    AudioManager.ADJUST_RAISE else AudioManager.ADJUST_LOWER
                manager.adjustStreamVolume(AudioManager.STREAM_MUSIC, direction, AudioManager.FLAG_SHOW_UI)
            }
            return true
        }
        return super.dispatchKeyEvent(event)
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
