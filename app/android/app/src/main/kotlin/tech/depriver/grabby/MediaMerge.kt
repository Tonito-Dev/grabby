package tech.depriver.grabby

import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaMuxer
import java.io.File
import java.nio.ByteBuffer

/// Copies the video track of one file and the audio track of another into a
/// single MP4 or WebM, interleaved by timestamp. Samples are copied as they
/// are, so it takes seconds and keeps the original quality.
object MediaMerge {
    fun merge(videoPath: String, audioPath: String, outPath: String) {
        val video = MediaExtractor().apply { setDataSource(videoPath) }
        val audio = MediaExtractor().apply { setDataSource(audioPath) }
        val format = if (outPath.endsWith(".webm", ignoreCase = true)) {
            MediaMuxer.OutputFormat.MUXER_OUTPUT_WEBM
        } else {
            MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4
        }
        File(outPath).delete()
        val muxer = MediaMuxer(outPath, format)
        try {
            val vIn = trackOf(video, "video/")
            val aIn = trackOf(audio, "audio/")
            video.selectTrack(vIn)
            audio.selectTrack(aIn)
            val vOut = muxer.addTrack(video.getTrackFormat(vIn))
            val aOut = muxer.addTrack(audio.getTrackFormat(aIn))
            muxer.start()

            val buffer = ByteBuffer.allocate(4 * 1024 * 1024)
            val info = MediaCodec.BufferInfo()
            var vDone = false
            var aDone = false
            while (!vDone || !aDone) {
                // Write whichever track is behind, so the file is interleaved.
                val useVideo = !vDone && (aDone || video.sampleTime <= audio.sampleTime)
                val ex = if (useVideo) video else audio
                val size = ex.readSampleData(buffer, 0)
                if (size < 0) {
                    if (useVideo) vDone = true else aDone = true
                    continue
                }
                info.set(
                    0,
                    size,
                    ex.sampleTime,
                    if (ex.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC != 0) MediaCodec.BUFFER_FLAG_KEY_FRAME else 0,
                )
                muxer.writeSampleData(if (useVideo) vOut else aOut, buffer, info)
                ex.advance()
            }
            muxer.stop()
        } finally {
            try { muxer.release() } catch (_: Exception) {}
            video.release()
            audio.release()
        }
    }

    private fun trackOf(ex: MediaExtractor, prefix: String): Int {
        for (i in 0 until ex.trackCount) {
            val mime = ex.getTrackFormat(i).getString(android.media.MediaFormat.KEY_MIME) ?: continue
            if (mime.startsWith(prefix)) return i
        }
        throw IllegalArgumentException("No $prefix track in file")
    }
}
