package rs.radioroom.media_volume

import android.content.Context
import android.media.AudioManager
import io.flutter.embedding.engine.plugins.FlutterPlugin

/**
 * Jacina zvuka medija (STREAM_MUSIC) preko sistemskog AudioManager-a.
 *
 * Interfejs MediaVolumeHostApi pravi Pigeon iz pigeons/media_volume.dart.
 * Dozvola nije potrebna: Android jacinu medija daje svakoj aplikaciji.
 */
class MediaVolumePlugin : FlutterPlugin, MediaVolumeHostApi {
    private lateinit var audio: AudioManager

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        audio = binding.applicationContext
            .getSystemService(Context.AUDIO_SERVICE) as AudioManager
        MediaVolumeHostApi.setUp(binding.binaryMessenger, this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        MediaVolumeHostApi.setUp(binding.binaryMessenger, null)
    }

    override fun getVolume(): VolumeMessage = VolumeMessage(
        level = audio.getStreamVolume(AudioManager.STREAM_MUSIC).toLong(),
        max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC).toLong(),
        isFixed = audio.isVolumeFixed,
    )

    override fun setVolume(level: Long): VolumeMessage {
        val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
        // Bez sistemskog prozorcica (flags = 0): klizac je vec na ekranu.
        audio.setStreamVolume(
            AudioManager.STREAM_MUSIC,
            level.coerceIn(0L, max.toLong()).toInt(),
            0,
        )
        // Vraca se ono sto je uredjaj prihvatio, ne ono sto je trazeno.
        return getVolume()
    }
}
