package ec.mueveteuio.app

import android.content.Intent
import android.widget.Toast
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    /** Null until something has to be said: the engine takes memory. */
    private var voice: Voice? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Flutter draws its own UI on a single surface and has no system
        // Toast, share sheet or voice; this channel asks Android.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "toast" -> {
                        val text = call.argument<String>("text").orEmpty()
                        Toast.makeText(applicationContext, text, Toast.LENGTH_SHORT).show()
                        result.success(null)
                    }
                    "share" -> {
                        val send = Intent(Intent.ACTION_SEND)
                            .setType("text/plain")
                            .putExtra(Intent.EXTRA_TEXT, call.argument<String>("text").orEmpty())
                        startActivity(Intent.createChooser(send, null))
                        result.success(null)
                    }
                    "say" -> {
                        val said = voice ?: Voice(applicationContext).also { voice = it }
                        said.say(call.argument<String>("text").orEmpty(), result::success)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        voice?.close()
        voice = null
        super.onDestroy()
    }

    private companion object {
        const val CHANNEL = "ec.mueveteuio.app/native"
    }
}
