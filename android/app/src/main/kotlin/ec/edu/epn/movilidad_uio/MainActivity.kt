package ec.edu.epn.movilidad_uio

import android.widget.Toast
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Flutter draws its own UI on a single surface and has no system
        // Toast; this channel asks Android to raise a real one.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "toast" -> {
                        val text = call.argument<String>("text").orEmpty()
                        Toast.makeText(applicationContext, text, Toast.LENGTH_SHORT).show()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private companion object {
        const val CHANNEL = "ec.edu.epn.movilidad_uio/native"
    }
}
