package tech.depriver.grabby

import android.content.ClipData
import android.content.Intent
import android.media.MediaScannerConnection
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Opens or shares a downloaded file through its media library entry,
        // so the receiving app is allowed to read it.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "grabby/files").setMethodCallHandler { call, result ->
            val path = call.argument<String>("path")
            val mime = call.argument<String>("mime") ?: "*/*"
            if ((call.method != "open" && call.method != "share") || path == null) {
                result.notImplemented()
                return@setMethodCallHandler
            }
            MediaScannerConnection.scanFile(this, arrayOf(path), arrayOf(mime)) { _, uri ->
                runOnUiThread {
                    if (uri == null) {
                        result.success(false)
                        return@runOnUiThread
                    }
                    val intent = if (call.method == "open") {
                        Intent(Intent.ACTION_VIEW).setDataAndType(uri, mime)
                    } else {
                        Intent(Intent.ACTION_SEND).setType(mime).putExtra(Intent.EXTRA_STREAM, uri)
                    }
                    // Show the real filename in the share preview, not the media id.
                    val name = File(path).name
                    intent.putExtra(Intent.EXTRA_TITLE, name)
                    intent.clipData = ClipData.newUri(contentResolver, name, uri)
                    intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    try {
                        val title = if (call.method == "open") "Open with" else "Share"
                        startActivity(Intent.createChooser(intent, title))
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
            }
        }
    }
}
