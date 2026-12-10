package tech.depriver.grabby

import android.content.res.AssetManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import android.os.Build
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import java.nio.ByteBuffer
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Makes a short lyric video: the card background with the lyrics scrolling
 * and filling in as they are sung, plus the matching part of the song.
 *
 * Frames are drawn with a Canvas straight into the H.264 encoder's input
 * surface. The audio (AAC) is copied from the song without re-encoding.
 */
object LyricVideo {
    class Line(val atMs: Long, val text: String)

    private const val FPS = 30
    private const val SCROLL_MS = 380f

    /**
     * @param area where the lyrics go, as fractions of the frame
     *   (left, top, right, bottom).
     * @param progress called with 0..1 as frames are made.
     */
    fun make(
        assets: AssetManager,
        backgroundPath: String,
        audioPath: String?,
        outPath: String,
        width: Int,
        height: Int,
        lines: List<Line>,
        focusFirst: Int,
        focusLast: Int,
        startMs: Long,
        endMs: Long,
        area: RectF,
        progress: (Float) -> Unit,
    ) {
        require(Build.VERSION.SDK_INT >= 23) { "Needs Android 6 or later" }
        val bg = BitmapFactory.decodeFile(backgroundPath) ?: error("No background")
        val box = RectF(area.left * width, area.top * height, area.right * width, area.bottom * height)
        val font = try {
            Typeface.createFromAsset(assets, "flutter_assets/assets/fonts/Geist-Bold.ttf")
        } catch (e: Exception) {
            Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        }
        val scene = Scene(lines, box, font, width, focusFirst, focusLast)

        // Audio first: its format must be known before the muxer starts.
        var extractor: MediaExtractor? = null
        var audioFormat: MediaFormat? = null
        if (audioPath != null) {
            val ex = MediaExtractor()
            try {
                ex.setDataSource(audioPath)
                for (i in 0 until ex.trackCount) {
                    val f = ex.getTrackFormat(i)
                    if (f.getString(MediaFormat.KEY_MIME) == MediaFormat.MIMETYPE_AUDIO_AAC) {
                        ex.selectTrack(i)
                        audioFormat = f
                        extractor = ex
                        break
                    }
                }
            } catch (e: Exception) {
                android.util.Log.w("grabby", "lyric video: no audio", e)
            }
            if (extractor == null) ex.release()
        }

        val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
        fun format(baseline: Boolean) = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, width, height).apply {
            setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
            setInteger(MediaFormat.KEY_BIT_RATE, if (height > width) 6_000_000 else 4_000_000)
            setInteger(MediaFormat.KEY_FRAME_RATE, FPS)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
            if (baseline) setInteger(MediaFormat.KEY_PROFILE, MediaCodecInfo.CodecProfileLevel.AVCProfileBaseline)
        }
        try {
            codec.configure(format(true), null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        } catch (e: Exception) {
            codec.reset()
            codec.configure(format(false), null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        }
        val surface = codec.createInputSurface()
        codec.start()

        val muxer = MediaMuxer(outPath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        var videoTrack = -1
        var audioTrack = -1
        val total = max(1, ((endMs - startMs) * FPS / 1000.0).roundToInt())
        // When each frame was handed to the encoder (µs, the clock surface
        // timestamps use), to give every encoded frame its place in the clip
        // even if the encoder drops or reorders some.
        val before = LongArray(total)
        val after = LongArray(total)
        var postedCount = 0
        val lock = Object()
        var failure: Throwable? = null

        val drain = Thread {
            try {
                val info = MediaCodec.BufferInfo()
                var last = -1
                while (true) {
                    val i = codec.dequeueOutputBuffer(info, 10_000)
                    if (i == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        videoTrack = muxer.addTrack(codec.outputFormat)
                        audioFormat?.let { audioTrack = muxer.addTrack(it) }
                        muxer.start()
                    } else if (i >= 0) {
                        val buf = codec.getOutputBuffer(i)!!
                        val config = info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0
                        if (!config && info.size > 0 && videoTrack >= 0) {
                            // Times must keep increasing (no reordered frames
                            // with a baseline stream).
                            val frame = max(last + 1, synchronized(lock) { frameAt(before, after, postedCount, info.presentationTimeUs) })
                            last = frame
                            info.presentationTimeUs = frame * 1_000_000L / FPS
                            buf.position(info.offset)
                            buf.limit(info.offset + info.size)
                            muxer.writeSampleData(videoTrack, buf, info)
                        }
                        codec.releaseOutputBuffer(i, false)
                        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
                    }
                }
            } catch (t: Throwable) {
                failure = t
            }
        }
        drain.start()

        try {
            val dst = Rect(0, 0, width, height)
            val bgPaint = Paint(Paint.FILTER_BITMAP_FLAG)
            for (f in 0 until total) {
                failure?.let { throw it }
                val t = startMs + f * 1000L / FPS
                val canvas = surface.lockHardwareCanvas()
                try {
                    canvas.drawColor(Color.BLACK)
                    canvas.drawBitmap(bg, null, dst, bgPaint)
                    scene.draw(canvas, t)
                } finally {
                    synchronized(lock) {
                        before[f] = System.nanoTime() / 1000
                        after[f] = Long.MAX_VALUE
                        postedCount = f + 1
                    }
                    surface.unlockCanvasAndPost(canvas)
                    synchronized(lock) { after[f] = System.nanoTime() / 1000 }
                }
                if (f % 6 == 0) progress(f.toFloat() / total * 0.95f)
            }
            codec.signalEndOfInputStream()
            drain.join(20_000)
            failure?.let { throw it }
            check(videoTrack >= 0) { "The encoder made no video" }

            // The song for the same stretch, timestamps moved to start at 0.
            val ex = extractor
            if (ex != null && audioTrack >= 0) {
                val buf = ByteBuffer.allocate(1 shl 20)
                val info = MediaCodec.BufferInfo()
                ex.seekTo(startMs * 1000, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
                while (true) {
                    val size = ex.readSampleData(buf, 0)
                    if (size < 0) break
                    val at = ex.sampleTime
                    if (at >= endMs * 1000) break
                    if (at >= startMs * 1000) {
                        info.set(0, size, at - startMs * 1000, if (ex.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC != 0) MediaCodec.BUFFER_FLAG_KEY_FRAME else 0)
                        muxer.writeSampleData(audioTrack, buf, info)
                    }
                    ex.advance()
                }
            }
            progress(1f)
        } finally {
            try { codec.stop() } catch (_: Exception) {}
            codec.release()
            surface.release()
            try { muxer.stop() } catch (_: Exception) {}
            muxer.release()
            extractor?.release()
            bg.recycle()
        }
    }

    /**
     * The frame an encoded buffer belongs to: the one being posted when the
     * surface stamped it [us], or the closest otherwise.
     */
    private fun frameAt(before: LongArray, after: LongArray, count: Int, us: Long): Int {
        if (count == 0) return 0
        var lo = 0
        var hi = count - 1
        while (lo < hi) {
            val mid = (lo + hi + 1) / 2
            if (before[mid] <= us) lo = mid else hi = mid - 1
        }
        if (before[lo] <= us && us <= after[lo]) return lo
        val next = min(lo + 1, count - 1)
        return if (abs(before[next] - us) < abs(us - after[lo].coerceAtMost(us))) next else lo
    }

    /** The lyrics, laid out once and drawn at any moment of the song. */
    private class Scene(val lines: List<Line>, val box: RectF, font: Typeface, frameWidth: Int, val first: Int, val last: Int) {
        val paint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = font
            color = Color.WHITE
        }
        val layouts: List<StaticLayout?>
        val tops: FloatArray
        val gap: Float

        init {
            // The largest size at which the longest line still fits nicely.
            val u = frameWidth / 100f
            var size = 7.4f * u
            while (true) {
                paint.textSize = size
                paint.letterSpacing = -0.02f
                val tallest = lines.maxOfOrNull { if (it.text.isBlank()) 0 else layout(it.text).height } ?: 0
                if (tallest <= box.height() * 0.42f || size <= 4.6f * u) break
                size *= 0.94f
            }
            gap = paint.textSize * 0.55f
            layouts = lines.map { if (it.text.isBlank()) null else layout(it.text) }
            tops = FloatArray(lines.size)
            var y = 0f
            for (i in lines.indices) {
                tops[i] = y
                y += (layouts[i]?.height ?: 0) + gap
            }
        }

        fun layout(text: String): StaticLayout =
            StaticLayout.Builder.obtain(text, 0, text.length, paint, box.width().toInt())
                .setAlignment(Layout.Alignment.ALIGN_NORMAL)
                .setLineSpacing(0f, 1.1f)
                .setIncludePad(false)
                .build()

        fun center(i: Int): Float = tops[i] + (layouts[i]?.height ?: 0) / 2f

        fun current(t: Long): Int {
            var cur = 0
            for (i in lines.indices) if (lines[i].atMs <= t) cur = i
            // Only the quote is sung; the lines around it stay faded.
            return cur.coerceIn(first, last)
        }

        fun draw(canvas: Canvas, t: Long) {
            val cur = current(t)
            // Glide from the previous line to the current one.
            val since = (t - lines[cur].atMs).toFloat()
            val k = ease(min(1f, max(0f, since / SCROLL_MS)))
            val prev = if (cur > 0) center(cur - 1) else center(cur)
            val focus = prev + (center(cur) - prev) * k
            val dy = box.centerY() - focus

            canvas.save()
            canvas.clipRect(box.left - box.width(), box.top, box.right + box.width(), box.bottom)
            for (i in lines.indices) {
                val l = layouts[i] ?: continue
                val top = tops[i] + dy
                if (top > box.bottom || top + l.height < box.top) continue
                // Lines fade towards the edges of the lyrics area.
                val mid = top + l.height / 2f
                val edge = 1f - min(1f, abs(mid - box.centerY()) / (box.height() / 2f))
                canvas.save()
                canvas.translate(box.left, top)
                if (i == cur) {
                    val end = if (i + 1 < lines.size) lines[i + 1].atMs else lines[i].atMs + 4000
                    val p = min(1f, max(0f, (t - lines[i].atMs).toFloat() / max(1L, end - lines[i].atMs)))
                    sweep(canvas, l, p, edge)
                } else {
                    val near = if (abs(i - cur) == 1) 0.42f else 0.24f
                    paint.shader = null
                    paint.alpha = (255 * near * (0.35f + 0.65f * edge)).roundToInt()
                    l.draw(canvas)
                }
                canvas.restore()
            }
            canvas.restore()
            paint.shader = null
            paint.alpha = 255
        }

        /** The sung part bright, the rest dim, filling row by row. */
        fun sweep(canvas: Canvas, l: StaticLayout, p: Float, edge: Float) {
            paint.shader = null
            paint.alpha = (255 * 0.42f).roundToInt()
            l.draw(canvas)

            val widths = FloatArray(l.lineCount) { l.getLineWidth(it) }
            val total = widths.sum()
            var filled = p * total
            val feather = paint.textSize * 0.9f
            paint.alpha = (255 * (0.6f + 0.4f * edge)).roundToInt()
            for (r in 0 until l.lineCount) {
                val w = widths[r]
                val here = min(w, max(0f, filled))
                filled -= w
                if (here <= 0f) break
                val left = l.getLineLeft(r)
                val x = left + here
                paint.shader = if (here >= w) null else
                    LinearGradient(x - feather, 0f, x, 0f, Color.WHITE, Color.TRANSPARENT, Shader.TileMode.CLAMP)
                canvas.save()
                canvas.clipRect(left - 4f, l.getLineTop(r).toFloat(), left + w + 4f, l.getLineBottom(r).toFloat())
                l.draw(canvas)
                canvas.restore()
            }
            paint.shader = null
        }

        fun ease(x: Float): Float = 1f - (1f - x) * (1f - x) * (1f - x)
    }
}
