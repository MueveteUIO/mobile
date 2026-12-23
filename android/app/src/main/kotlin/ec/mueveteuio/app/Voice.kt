package ec.mueveteuio.app

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.os.Build
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import java.util.Locale

/** Says when to get off, in Spanish and over the music, which goes down. */
class Voice(context: Context) : TextToSpeech.OnInitListener {
    private val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val sound = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_ASSISTANCE_NAVIGATION_GUIDANCE)
        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
        .build()
    private val focus =
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            null
        } else {
            AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
                .setAudioAttributes(sound)
                .build()
        }

    /** Null until the engine of the phone answers. */
    private var speaks: Boolean? = null
    private val waiting = mutableListOf<() -> Unit>()

    // Last: an engine that fails answers before its constructor is over.
    private val engine = TextToSpeech(context, this)

    override fun onInit(status: Int) {
        speaks = status == TextToSpeech.SUCCESS && inSpanish()
        waiting.forEach { it() }
        waiting.clear()
    }

    private fun inSpanish(): Boolean {
        // The Spanish of America; any other when the phone lacks it.
        if (engine.setLanguage(Locale("es", "US")) < TextToSpeech.LANG_AVAILABLE) return false
        engine.setAudioAttributes(sound)
        engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(id: String?) = Unit
            override fun onDone(id: String?) = musicBack(id)
            override fun onStop(id: String?, interrupted: Boolean) = musicBack(id)

            @Deprecated("Required by the class")
            override fun onError(id: String?) = musicBack(id)
        })
        return true
    }

    /** [done] tells whether the phone has a voice in Spanish. */
    fun say(text: String, done: (Boolean) -> Unit) {
        when (speaks) {
            null -> waiting += { say(text, done) }
            false -> done(false)
            true -> {
                if (!silent()) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        focus?.let(audio::requestAudioFocus)
                    }
                    // Bluetooth headphones wake up late, and the sound of the
                    // notification comes first.
                    engine.playSilentUtterance(LEAD_MS, TextToSpeech.QUEUE_ADD, LEAD)
                    engine.speak(text, TextToSpeech.QUEUE_ADD, null, CUE)
                }
                done(true)
            }
        }
    }

    fun close() = engine.shutdown()

    private fun musicBack(id: String?) {
        if (id == CUE && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            focus?.let(audio::abandonAudioFocusRequest)
        }
    }

    /** A phone on silent only speaks into the ears of its owner. */
    private fun silent() =
        audio.ringerMode != AudioManager.RINGER_MODE_NORMAL &&
            audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS).none { it.type in HEADPHONES }

    private companion object {
        const val LEAD = "lead"
        const val CUE = "cue"
        const val LEAD_MS = 900L
        val HEADPHONES = setOf(
            AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
            AudioDeviceInfo.TYPE_WIRED_HEADSET,
            AudioDeviceInfo.TYPE_USB_HEADSET,
            AudioDeviceInfo.TYPE_BLUETOOTH_A2DP,
            AudioDeviceInfo.TYPE_BLE_HEADSET,
            AudioDeviceInfo.TYPE_HEARING_AID,
        )
    }
}
