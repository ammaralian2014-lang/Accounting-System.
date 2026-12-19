package com.business.accounting

import android.media.AudioManager
import android.media.ToneGenerator
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val barcodeSoundChannel = "business_accounting/barcode_sound"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, barcodeSoundChannel)
            .setMethodCallHandler { call, result ->
                if (call.method == "playSuccessBeep") {
                    try {
                        val tone = ToneGenerator(AudioManager.STREAM_MUSIC, 80)
                        tone.startTone(ToneGenerator.TONE_PROP_BEEP, 130)
                        Handler(Looper.getMainLooper()).postDelayed(
                            { tone.release() },
                            250
                        )
                        result.success(null)
                    } catch (error: Exception) {
                        result.error("BEEP_FAILED", error.message, null)
                    }
                } else {
                    result.notImplemented()
                }
            }
    }
}
