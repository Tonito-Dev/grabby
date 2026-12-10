package tech.depriver.grabby

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ClipData
import android.content.Intent
import android.media.AudioManager
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.core.content.FileProvider
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

// AudioServiceActivity shares its Flutter engine with the music service,
// so playback survives the screen being closed.
class MainActivity : AudioServiceActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        createDownloadChannel()
        super.onCreate(savedInstanceState)
    }

    // The download engine posts on this channel and keeps an existing
    // channel's importance, so create it first at normal importance:
    // finished downloads then alert (the engine stays silent while grabby
    // is on screen, and progress alerts only once).
    private fun createDownloadChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        if (manager.getNotificationChannel(DOWNLOAD_CHANNEL) != null) return
        val channel = NotificationChannel(DOWNLOAD_CHANNEL, "Downloads", NotificationManager.IMPORTANCE_DEFAULT).apply {
            description = "Download progress and finished downloads"
            setShowBadge(true)
        }
        manager.createNotificationChannel(channel)
    }

    companion object {
        private const val DOWNLOAD_CHANNEL = "background_downloader"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Lyric videos: made on a background thread, progress sent back.
        val video = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "grabby/lyricvideo")
        video.setMethodCallHandler { call, result ->
            if (call.method != "make") return@setMethodCallHandler result.notImplemented()
            val raw = call.argument<List<Map<String, Any>>>("lines")!!
            val lines = raw.map { LyricVideo.Line((it["at"] as Number).toLong(), it["text"] as String) }
            val area = call.argument<List<Double>>("area")!!
            Thread {
                var last = -1
                val error = try {
                    LyricVideo.make(
                        assets = assets,
                        backgroundPath = call.argument<String>("background")!!,
                        audioPath = call.argument<String>("audio"),
                        outPath = call.argument<String>("out")!!,
                        width = call.argument<Int>("width")!!,
                        height = call.argument<Int>("height")!!,
                        lines = lines,
                        focusFirst = call.argument<Int>("focusFirst")!!,
                        focusLast = call.argument<Int>("focusLast")!!,
                        startMs = (call.argument<Number>("start")!!).toLong(),
                        endMs = (call.argument<Number>("end")!!).toLong(),
                        area = android.graphics.RectF(area[0].toFloat(), area[1].toFloat(), area[2].toFloat(), area[3].toFloat()),
                    ) { p ->
                        val pct = (p * 100).toInt()
                        if (pct != last) {
                            last = pct
                            runOnUiThread { video.invokeMethod("progress", p.toDouble()) }
                        }
                    }
                    null
                } catch (e: Throwable) {
                    android.util.Log.e("grabby", "lyric video failed", e)
                    e.message ?: e.javaClass.simpleName
                }
                runOnUiThread { if (error == null) result.success(true) else result.error("failed", error, null) }
            }.start()
        }
        // Opens or shares a downloaded file so the receiving app may read it:
        // through its media library entry, or our file provider as a fallback.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "grabby/files").setMethodCallHandler { call, result ->
            // The phone's media volume, as 0..1, for the player's volume gesture.
            if (call.method == "getVolume" || call.method == "setVolume") {
                val audio = getSystemService(AudioManager::class.java)
                val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                if (call.method == "setVolume") {
                    val value = (call.argument<Double>("value") ?: 0.0).coerceIn(0.0, 1.0)
                    audio.setStreamVolume(AudioManager.STREAM_MUSIC, Math.round(value * max).toInt(), 0)
                }
                result.success(audio.getStreamVolume(AudioManager.STREAM_MUSIC).toDouble() / max)
                return@setMethodCallHandler
            }
            if (call.method == "shareText") {
                val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, call.argument<String>("text"))
                result.success(try { startActivity(Intent.createChooser(send, "Share")); true } catch (e: Exception) { false })
                return@setMethodCallHandler
            }
            // Joins a picture-only and a sound-only file into one (no re-encode).
            if (call.method == "mergeAv") {
                val video = call.argument<String>("video")!!
                val audio = call.argument<String>("audio")!!
                val out = call.argument<String>("out")!!
                Thread {
                    val ok = try { MediaMerge.merge(video, audio, out); true } catch (e: Exception) {
                        android.util.Log.e("grabby", "mergeAv failed", e); false
                    }
                    runOnUiThread { result.success(ok) }
                }.start()
                return@setMethodCallHandler
            }
            if (call.method == "notificationSettings") {
                val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                result.success(try { startActivity(intent); true } catch (e: Exception) { false })
                return@setMethodCallHandler
            }
            val path = call.argument<String>("path")
            val mime = call.argument<String>("mime") ?: "*/*"
            if ((call.method != "open" && call.method != "share") || path == null || !File(path).exists()) {
                if (call.method == "open" || call.method == "share") result.success(false) else result.notImplemented()
                return@setMethodCallHandler
            }
            MediaScannerConnection.scanFile(this, arrayOf(path), arrayOf(mime)) { _, scanned ->
                runOnUiThread {
                    val uri = scanned ?: providerUri(path)
                    result.success(uri != null && launch(call.method, uri, path, mime))
                }
            }
        }
    }

    private fun providerUri(path: String): Uri? = try {
        FileProvider.getUriForFile(this, "$packageName.com.bbflight.background_downloader.fileprovider", File(path))
    } catch (e: Exception) {
        null
    }

    private fun launch(method: String, uri: Uri, path: String, mime: String): Boolean {
        val name = File(path).name
        val intent = if (method == "open") {
            Intent(Intent.ACTION_VIEW).setDataAndType(uri, mime)
        } else {
            Intent(Intent.ACTION_SEND).setType(mime).putExtra(Intent.EXTRA_STREAM, uri)
        }
        // Show the real filename in the share preview, not the media id.
        intent.putExtra(Intent.EXTRA_TITLE, name)
        intent.clipData = ClipData.newUri(contentResolver, name, uri)
        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        return try {
            startActivity(Intent.createChooser(intent, if (method == "open") "Open with" else "Share"))
            true
        } catch (e: Exception) {
            false
        }
    }
}
