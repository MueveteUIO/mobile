package ec.mueveteuio.app

import android.content.ClipData
import android.content.Intent
import android.os.Bundle
import android.util.Log
import android.widget.Toast
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException

class MainActivity : FlutterActivity() {
    /** Null until something has to be said: the engine takes memory. */
    private var voice: Voice? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // Back from the recent apps: that tap was already attended to.
        if (savedInstanceState != null) intent.removeExtra(LINK)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
    }

    /** The last picture that was shared, until the next one. */
    private val shared get() = File(cacheDir, "share")

    private fun share(text: String, picture: ByteArray?) {
        val send = Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_TEXT, text)
        val file = picture?.let(::keep)
        if (file == null) {
            send.type = "text/plain"
        } else {
            val uri = FileProvider.getUriForFile(this, "$packageName.share", file)
            send.setType("image/png")
                .putExtra(Intent.EXTRA_STREAM, uri)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                // This is what carries the permission to the app that gets it.
                .clipData = ClipData.newRawUri(null, uri)
        }
        startActivity(Intent.createChooser(send, null))
    }

    /** Only the last picture stays, or none if the phone is full. */
    private fun keep(picture: ByteArray): File? {
        shared.deleteRecursively()
        // A folder of its own: apps remember a picture by its address.
        val file = File(shared, "${System.currentTimeMillis()}/ruta.png")
        return try {
            file.parentFile?.mkdirs()
            file.writeBytes(picture)
            file
        } catch (e: IOException) {
            Log.w("share", e)
            null
        }
    }

    /**
     * Back from the first screen puts the app away, as Android 12 and later
     * do on their own, instead of closing it: a trip may be going on.
     */
    override fun popSystemNavigator(): Boolean = moveTaskToBack(true)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Flutter draws its own UI on a single surface and has no system
        // Toast, share sheet, voice or widgets; this channel asks Android.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "toast" -> {
                        val text = call.argument<String>("text").orEmpty()
                        Toast.makeText(applicationContext, text, Toast.LENGTH_SHORT).show()
                        result.success(null)
                    }
                    "share" -> {
                        share(call.argument<String>("text").orEmpty(), call.argument("picture"))
                        result.success(null)
                    }
                    "forgetShared" -> {
                        shared.deleteRecursively()
                        result.success(null)
                    }
                    "say" -> {
                        val said = voice ?: Voice(applicationContext).also { voice = it }
                        said.say(call.argument<String>("text").orEmpty(), result::success)
                    }
                    "departures" -> {
                        DepartureWidget.save(
                            applicationContext,
                            call.argument<String>("json") ?: "[]",
                        )
                        result.success(null)
                    }
                    "canPinWidget" -> result.success(DepartureWidget.canPin(this))
                    "pinWidget" -> {
                        DepartureWidget.pin(this)
                        result.success(null)
                    }
                    "widgetLink" -> {
                        result.success(intent.getStringExtra(LINK))
                        intent.removeExtra(LINK)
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

    companion object {
        /** Where the tapped widget leads; the app asks for it once. */
        const val LINK = "link"
        private const val CHANNEL = "ec.mueveteuio.app/native"
    }
}
