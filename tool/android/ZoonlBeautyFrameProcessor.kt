package com.zoonllive.zoonl_live

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.os.SystemClock
import com.cloudwebrtc.webrtc.video.LocalVideoTrack
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.facelandmarker.FaceLandmarker
import org.webrtc.JavaI420Buffer
import org.webrtc.VideoFrame
import java.util.concurrent.atomic.AtomicReference
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * ZOONL-owned Android frame processor. It is attached to the existing
 * flutter_webrtc LocalVideoTrack before LiveKit publishes the track.
 */
class ZoonlBeautyFrameProcessor(
    context: Context,
    initialSettings: Map<String, Double>,
) : LocalVideoTrack.ExternalVideoFrameProcessing {
    private val settings = AtomicReference(initialSettings.toMap())
    private val landmarker: FaceLandmarker
    private var frameIndex = 0
    private var lastDetectionTimestampMs = 0L
    private var skinMask: BooleanArray? = null
    private var maskWidth = 0
    private var maskHeight = 0
    @Volatile private var closed = false

    init {
        val options = FaceLandmarker.FaceLandmarkerOptions.builder()
            .setBaseOptions(
                BaseOptions.builder()
                    .setModelAssetPath("face_landmarker.task")
                    .build(),
            )
            .setRunningMode(RunningMode.VIDEO)
            .setNumFaces(4)
            .setMinFaceDetectionConfidence(0.5f)
            .setMinFacePresenceConfidence(0.5f)
            .setMinTrackingConfidence(0.5f)
            .build()
        landmarker = FaceLandmarker.createFromOptions(context.applicationContext, options)
    }

    fun updateSettings(next: Map<String, Double>) {
        if (!closed) settings.set(next.toMap())
    }

    override fun onFrame(frame: VideoFrame): VideoFrame {
        if (closed) return frame
        val config = settings.get()
        val smoothing = value(config, "smoothing").coerceIn(0.0, 1.0)
        val saturation = value(config, "saturation", 1.0).coerceIn(0.0, 2.0)
        val contrast = value(config, "contrast", 1.0).coerceIn(0.0, 2.0)
        val warmth = value(config, "warmth").coerceIn(-1.0, 1.0)
        val brightness = value(config, "brightness").coerceIn(-0.5, 0.5)
        val tint = value(config, "tint").coerceIn(-1.0, 1.0)
        val whitening = value(config, "whitening").coerceIn(0.0, 1.0)
        val glow = value(config, "glow").coerceIn(0.0, 1.0)
        val hasWork = smoothing > 0.001 || saturation != 1.0 || contrast != 1.0 ||
            abs(warmth) > 0.001 || abs(brightness) > 0.001 ||
            abs(tint) > 0.001 || whitening > 0.001 || glow > 0.001
        if (!hasWork) return frame

        val source = try {
            frame.buffer.toI420()
        } catch (_: Throwable) {
            return frame
        }
        var output: JavaI420Buffer? = null
        try {
            val width = source.width
            val height = source.height
            output = JavaI420Buffer.allocate(width, height)
            copyPlane(source.dataY, source.strideY, output.dataY, output.strideY, width, height)
            val chromaWidth = (width + 1) / 2
            val chromaHeight = (height + 1) / 2
            copyPlane(source.dataU, source.strideU, output.dataU, output.strideU, chromaWidth, chromaHeight)
            copyPlane(source.dataV, source.strideV, output.dataV, output.strideV, chromaWidth, chromaHeight)

            if (smoothing > 0.001 || whitening > 0.001) {
                if (frameIndex % 2 == 0 || skinMask == null ||
                    maskWidth != width || maskHeight != height
                ) {
                    updateFaceMask(source, frame, width, height)
                }
                applySkinSmoothing(output, width, height, smoothing)
            }
            applyColorGrade(
                output, width, height, skinMask, saturation, contrast, warmth,
                brightness, tint, whitening, glow,
            )
            frameIndex++
            val processed = VideoFrame(output, frame.rotation, frame.timestampNs)
            output = null
            return processed
        } catch (_: Throwable) {
            output?.release()
            return frame
        } finally {
            source.release()
        }
    }

    private fun updateFaceMask(
        source: VideoFrame.I420Buffer,
        frame: VideoFrame,
        width: Int,
        height: Int,
    ) {
        val pixels = IntArray(width * height)
        val yPlane = source.dataY
        val uPlane = source.dataU
        val vPlane = source.dataV
        for (y in 0 until height) {
            for (x in 0 until width) {
                val yy = (yPlane.get(y * source.strideY + x).toInt() and 0xff).toDouble()
                val uu = (uPlane.get((y / 2) * source.strideU + x / 2).toInt() and 0xff) - 128.0
                val vv = (vPlane.get((y / 2) * source.strideV + x / 2).toInt() and 0xff) - 128.0
                val c = yy - 16.0
                val red = (1.164 * c + 1.596 * vv).roundToInt().coerceIn(0, 255)
                val green = (1.164 * c - 0.392 * uu - 0.813 * vv).roundToInt().coerceIn(0, 255)
                val blue = (1.164 * c + 2.017 * uu).roundToInt().coerceIn(0, 255)
                pixels[y * width + x] = Color.rgb(red, green, blue)
            }
        }
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        try {
            bitmap.setPixels(pixels, 0, width, 0, 0, width, height)
            val image = BitmapImageBuilder(bitmap).build()
            try {
                val timestamp = max(
                    lastDetectionTimestampMs + 1,
                    if (frame.timestampNs > 0) frame.timestampNs / 1_000_000L
                    else SystemClock.elapsedRealtime(),
                )
                lastDetectionTimestampMs = timestamp
                val result = landmarker.detectForVideo(image, timestamp)
                val faces = result.faceLandmarks().map { landmarks ->
                    landmarks.map { Point(it.x().toDouble(), it.y().toDouble()) }
                }
                skinMask = rasterizeSkinMask(width, height, faces)
                maskWidth = width
                maskHeight = height
            } finally {
                image.close()
            }
        } finally {
            bitmap.recycle()
        }
    }

    private fun rasterizeSkinMask(
        width: Int,
        height: Int,
        faces: List<List<Point>>,
    ): BooleanArray {
        val mask = BooleanArray(width * height)
        for (face in faces) {
            if (face.size < 468) continue
            val oval = select(face, FACE_OVAL)
            val protected = listOf(
                select(face, LEFT_EYE), select(face, RIGHT_EYE),
                select(face, LEFT_BROW), select(face, RIGHT_BROW),
                select(face, OUTER_LIPS), select(face, INNER_LIPS),
                select(face, LEFT_NOSTRIL), select(face, RIGHT_NOSTRIL),
            )
            val minX = (oval.minOf { it.x }.coerceIn(0.0, 1.0) * width).toInt().coerceIn(0, width - 1)
            val maxX = (oval.maxOf { it.x }.coerceIn(0.0, 1.0) * width).toInt().coerceIn(0, width - 1)
            val minY = (oval.minOf { it.y }.coerceIn(0.0, 1.0) * height).toInt().coerceIn(0, height - 1)
            val maxY = (oval.maxOf { it.y }.coerceIn(0.0, 1.0) * height).toInt().coerceIn(0, height - 1)
            for (y in minY..maxY) {
                for (x in minX..maxX) {
                    val nx = (x + 0.5) / width
                    val ny = (y + 0.5) / height
                    if (!inside(oval, nx, ny)) continue
                    if (protected.any { inside(it, nx, ny) }) continue
                    mask[y * width + x] = true
                }
            }
        }
        return mask
    }

    private fun applySkinSmoothing(
        output: JavaI420Buffer,
        width: Int,
        height: Int,
        amount: Double,
    ) {
        val mask = skinMask ?: return
        if (mask.size != width * height) return
        val yPlane = output.dataY
        val stride = output.strideY
        val original = ByteArray(width * height)
        for (y in 0 until height) {
            for (x in 0 until width) {
                original[y * width + x] = yPlane.get(y * stride + x)
            }
        }
        val blend = amount * 0.58
        for (y in 1 until height - 1) {
            for (x in 1 until width - 1) {
                val index = y * width + x
                if (!mask[index]) continue
                val center = original[index].toInt() and 0xff
                var total = 0
                var count = 0
                for (dy in -1..1) {
                    for (dx in -1..1) {
                        val neighbour = original[(y + dy) * width + x + dx].toInt() and 0xff
                        if (abs(neighbour - center) < 36) {
                            total += neighbour
                            count++
                        }
                    }
                }
                if (count == 0) continue
                val average = total.toDouble() / count
                val value = (center + (average - center) * blend).roundToInt().coerceIn(0, 255)
                yPlane.put(y * stride + x, value.toByte())
            }
        }
    }

    private fun applyColorGrade(
        output: JavaI420Buffer,
        width: Int,
        height: Int,
        faceMask: BooleanArray?,
        saturation: Double,
        contrast: Double,
        warmth: Double,
        brightness: Double,
        tint: Double,
        whitening: Double,
        glow: Double,
    ) {
        val yPlane = output.dataY
        val yStride = output.strideY
        for (y in 0 until height) {
            for (x in 0 until width) {
                val index = y * yStride + x
                val original = yPlane.get(index).toInt() and 0xff
                val luma = original.toDouble()
                val highlight = max(0.0, (luma - 150.0) / 105.0)
                val adjusted = (luma - 128.0) * contrast + 128.0 +
                    brightness * 255.0 + whitening * 20.0 + highlight * glow * 18.0
                yPlane.put(index, adjusted.roundToInt().coerceIn(0, 255).toByte())
            }
        }
        val chromaWidth = (width + 1) / 2
        val chromaHeight = (height + 1) / 2
        val uPlane = output.dataU
        val vPlane = output.dataV
        for (y in 0 until chromaHeight) {
            for (x in 0 until chromaWidth) {
                val ui = y * output.strideU + x
                val vi = y * output.strideV + x
                val u = (uPlane.get(ui).toInt() and 0xff) - 128.0
                val v = (vPlane.get(vi).toInt() and 0xff) - 128.0
                val nextU = u * saturation - warmth * 11.0 - tint * 9.0
                val nextV = v * saturation + warmth * 11.0 + tint * 9.0
                uPlane.put(ui, (nextU + 128.0).roundToInt().coerceIn(0, 255).toByte())
                vPlane.put(vi, (nextV + 128.0).roundToInt().coerceIn(0, 255).toByte())
            }
        }
    }

    fun close() {
        if (closed) return
        closed = true
        try { landmarker.close() } catch (_: Throwable) {}
        skinMask = null
    }

    private fun value(map: Map<String, Double>, key: String, fallback: Double = 0.0): Double =
        map[key] ?: fallback

    private fun copyPlane(
        source: java.nio.ByteBuffer,
        sourceStride: Int,
        target: java.nio.ByteBuffer,
        targetStride: Int,
        width: Int,
        height: Int,
    ) {
        for (row in 0 until height) {
            for (column in 0 until width) {
                target.put(row * targetStride + column, source.get(row * sourceStride + column))
            }
        }
    }

    private fun select(points: List<Point>, indices: IntArray): List<Point> =
        indices.map { points[it] }

    private fun inside(polygon: List<Point>, x: Double, y: Double): Boolean {
        if (polygon.size < 3) return false
        var inside = false
        var j = polygon.lastIndex
        for (i in polygon.indices) {
            val a = polygon[i]
            val b = polygon[j]
            if ((a.y > y) != (b.y > y)) {
                val denominator = b.y - a.y
                val safe = if (abs(denominator) < 1e-12) 1e-12 else denominator
                if (x < (b.x - a.x) * (y - a.y) / safe + a.x) inside = !inside
            }
            j = i
        }
        return inside
    }

    private data class Point(val x: Double, val y: Double)

    companion object {
        private val FACE_OVAL = intArrayOf(
            10, 338, 297, 332, 284, 251, 389, 356, 454, 323, 361, 288,
            397, 365, 379, 378, 400, 377, 152, 148, 176, 149, 150, 136,
            172, 58, 132, 93, 234, 127, 162, 21, 54, 103, 67, 109,
        )
        private val LEFT_EYE = intArrayOf(33, 160, 158, 133, 153, 144)
        private val RIGHT_EYE = intArrayOf(362, 385, 387, 263, 373, 380)
        private val LEFT_BROW = intArrayOf(70, 63, 105, 66, 107)
        private val RIGHT_BROW = intArrayOf(336, 296, 334, 293, 300)
        private val OUTER_LIPS = intArrayOf(
            61, 146, 91, 181, 84, 17, 314, 405, 321, 375, 291, 308,
            324, 318, 402, 317, 14, 87, 178, 88, 95,
        )
        private val INNER_LIPS = intArrayOf(78, 191, 80, 81, 82, 13, 312, 311, 310, 415, 308, 14)
        private val LEFT_NOSTRIL = intArrayOf(98, 97, 2, 326, 327)
        private val RIGHT_NOSTRIL = intArrayOf(129, 98, 2, 358, 327)
    }
}
