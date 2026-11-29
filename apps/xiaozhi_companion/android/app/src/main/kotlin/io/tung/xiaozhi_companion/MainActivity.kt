package io.tung.xiaozhi_companion

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var audio: CompanionAudio? = null
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
