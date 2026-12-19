package com.zoonllive.zoonl_live

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.os.SystemClock
import android.util.Log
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
    private var lastFaceSeenTimestampMs = 0L
    private var lastEyeBlinkLeft = 0.0
    private var lastEyeBlinkRight = 0.0
    private var facialTransformMatrix: FloatArray? = null
    private var lastProcessingError: String? = null
    private var skinMask: BooleanArray? = null
    private var lipMask: BooleanArray? = null
    private var eyeMask: BooleanArray? = null
    private var eyelinerMask: BooleanArray? = null
    private var cheekMask: BooleanArray? = null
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
            .setOutputFaceBlendshapes(true)
            .setOutputFacialTransformationMatrixes(true)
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
        val fade = value(config, "fade").coerceIn(0.0, 1.0)
        val vignette = value(config, "vignette").coerceIn(0.0, 1.0)
        val grain = value(config, "grain").coerceIn(0.0, 1.0)
        val highlights = value(config, "highlights").coerceIn(-1.0, 1.0)
        val shadows = value(config, "shadows").coerceIn(-1.0, 1.0)
        val lipstick = value(config, "lipstick").coerceIn(0.0, 1.0)
        val blush = value(config, "blush").coerceIn(0.0, 1.0)
        val eyeshadow = value(config, "eyeshadow").coerceIn(0.0, 1.0)
        val eyeliner = value(config, "eyeliner").coerceIn(0.0, 1.0)
        val eyeBrightness = value(config, "eyeBrightness").coerceIn(0.0, 1.0)
        val needsFaceMask = smoothing > 0.001 || whitening > 0.001 ||
            lipstick > 0.001 || blush > 0.001 || eyeshadow > 0.001 ||
            eyeliner > 0.001 || eyeBrightness > 0.001
        val hasWork = needsFaceMask || saturation != 1.0 || contrast != 1.0 ||
            abs(warmth) > 0.001 || abs(brightness) > 0.001 ||
            abs(tint) > 0.001 || glow > 0.001 || fade > 0.001 ||
            vignette > 0.001 || grain > 0.001 ||
            abs(highlights) > 0.001 || abs(shadows) > 0.001
        if (!hasWork) return frame

        // WebRTC's toI420() is nullable. A frame without an I420 buffer
        // cannot be processed safely, so preserve and pass through that frame.
        val source = try {
            frame.buffer.toI420() ?: return frame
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

            if (needsFaceMask) {
                if (frameIndex % 2 == 0 || skinMask == null ||
                    maskWidth != width || maskHeight != height
                ) {
                    updateFaceMask(source, frame, width, height)
                }
                applySkinSmoothing(output, width, height, smoothing)
            }
            applyColorGrade(
                output, width, height, skinMask, saturation, contrast, warmth,
                brightness, tint, whitening, glow, fade, vignette, grain,
                highlights, shadows,
            )
            if (lipstick > 0.001 || blush > 0.001 || eyeshadow > 0.001 ||
                eyeliner > 0.001 || eyeBrightness > 0.001
            ) {
                applyMakeup(
                    output, width, height, lipstick, blush, eyeshadow,
                    eyeliner, eyeBrightness * (1.0 - max(lastEyeBlinkLeft, lastEyeBlinkRight)).coerceIn(0.0, 1.0),
                )
            }
            frameIndex++
            val processed = VideoFrame(output, frame.rotation, frame.timestampNs)
            output = null
            return processed
        } catch (error: Throwable) {
            lastProcessingError = "Frame processing failed: ${error.javaClass.simpleName}: ${error.message}"
            Log.e(TAG, lastProcessingError ?: "ZOONL beauty frame processing failed", error)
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
                // Blendshape coefficients are expression signals, not geometry.
                // Use eye-blink scores to avoid brightening closed eyelids.
                val blendshapes = result.faceBlendshapes().orElse(emptyList())
                val firstFaceCategories = blendshapes.firstOrNull().orEmpty()
                lastEyeBlinkLeft = firstFaceCategories.firstOrNull {
                    it.categoryName() == "eyeBlinkLeft"
                }?.score()?.toDouble() ?: 0.0
                lastEyeBlinkRight = firstFaceCategories.firstOrNull {
                    it.categoryName() == "eyeBlinkRight"
                }?.score()?.toDouble() ?: 0.0
                // The transform is retained as tracking metadata for future
                // pose-anchored AR placement. Normalized landmarks already
                // live in image coordinates, so do not transform them twice.
                facialTransformMatrix = result.facialTransformationMatrixes()
                    .orElse(emptyList()).firstOrNull()?.copyOf()
                lastProcessingError = null
                if (faces.isNotEmpty()) {
                    // Keep the last valid landmarks through brief detector dropouts.
                    // This prevents makeup and skin retouch from blinking off during motion.
                    skinMask = rasterizeSkinMask(width, height, faces)
                    lipMask = rasterizeFeatureMask(width, height, faces, listOf(OUTER_LIPS))
                    eyeMask = rasterizeFeatureMask(width, height, faces, listOf(LEFT_EYE, RIGHT_EYE))
                    eyelinerMask = eyeMask?.let { edgeMask(it, width, height) }
                    cheekMask = rasterizeCheekMask(width, height, faces)
                    lastFaceSeenTimestampMs = timestamp
                    maskWidth = width
                    maskHeight = height
                } else if (lastFaceSeenTimestampMs == 0L || timestamp - lastFaceSeenTimestampMs > 350L) {
                    skinMask = null
                    lipMask = null
                    eyeMask = null
                    eyelinerMask = null
                    cheekMask = null
                    maskWidth = width
                    maskHeight = height
                }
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

    private fun rasterizeFeatureMask(
        width: Int,
        height: Int,
        faces: List<List<Point>>,
        regions: List<IntArray>,
    ): BooleanArray {
        val mask = BooleanArray(width * height)
        for (face in faces) {
            if (face.size < 468) continue
            for (indices in regions) {
                val polygon = select(face, indices)
                val minX = (polygon.minOf { it.x }.coerceIn(0.0, 1.0) * width).toInt().coerceIn(0, width - 1)
                val maxX = (polygon.maxOf { it.x }.coerceIn(0.0, 1.0) * width).toInt().coerceIn(0, width - 1)
                val minY = (polygon.minOf { it.y }.coerceIn(0.0, 1.0) * height).toInt().coerceIn(0, height - 1)
                val maxY = (polygon.maxOf { it.y }.coerceIn(0.0, 1.0) * height).toInt().coerceIn(0, height - 1)
                for (y in minY..maxY) for (x in minX..maxX) {
                    if (inside(polygon, (x + 0.5) / width, (y + 0.5) / height)) {
                        mask[y * width + x] = true
                    }
                }
            }
        }
        return mask
    }

    private fun rasterizeCheekMask(
        width: Int,
        height: Int,
        faces: List<List<Point>>,
    ): BooleanArray {
        val mask = BooleanArray(width * height)
        for (face in faces) {
            if (face.size < 468) continue
            for (index in intArrayOf(205, 425)) {
                val center = face[index]
                val radiusX = 0.055
                val radiusY = 0.035
                val minX = ((center.x - radiusX).coerceIn(0.0, 1.0) * width).toInt()
                val maxX = ((center.x + radiusX).coerceIn(0.0, 1.0) * width).toInt()
                val minY = ((center.y - radiusY).coerceIn(0.0, 1.0) * height).toInt()
                val maxY = ((center.y + radiusY).coerceIn(0.0, 1.0) * height).toInt()
                for (y in minY until maxY.coerceAtMost(height)) {
                    for (x in minX until maxX.coerceAtMost(width)) {
                        val dx = (x + 0.5 - center.x * width) / (radiusX * width)
                        val dy = (y + 0.5 - center.y * height) / (radiusY * height)
                        if (dx * dx + dy * dy <= 1.0) mask[y * width + x] = true
                    }
                }
            }
        }
        return mask
    }

    private fun edgeMask(source: BooleanArray, width: Int, height: Int): BooleanArray {
        val output = BooleanArray(source.size)
        for (y in 1 until height - 1) for (x in 1 until width - 1) {
            val index = y * width + x
            if (!source[index]) continue
            if (!source[index - 1] || !source[index + 1] ||
                !source[index - width] || !source[index + width]
            ) output[index] = true
        }
        return output
    }

    private fun applyMakeup(
        output: JavaI420Buffer,
        width: Int,
        height: Int,
        lipstick: Double,
        blush: Double,
        eyeshadow: Double,
        eyeliner: Double,
        eyeBrightness: Double,
    ) {
        val lips = lipMask
        val eyes = eyeMask
        val liner = eyelinerMask
        val cheeks = cheekMask
        val yPlane = output.dataY
        val yStride = output.strideY
        for (y in 0 until height) for (x in 0 until width) {
            val index = y * width + x
            val planeIndex = y * yStride + x
            var value = yPlane.get(planeIndex).toInt() and 0xff
            if (lips?.getOrNull(index) == true && lipstick > 0.001) {
                value -= (lipstick * 7).roundToInt()
            }
            if (eyes?.getOrNull(index) == true && eyeshadow > 0.001) {
                value -= (eyeshadow * 5).roundToInt()
                value += (eyeBrightness * 13).roundToInt()
            }
            if (liner?.getOrNull(index) == true && eyeliner > 0.001) {
                value -= (eyeliner * 46).roundToInt()
            }
            if (cheeks?.getOrNull(index) == true && blush > 0.001) {
                value += (blush * 2).roundToInt()
            }
            yPlane.put(planeIndex, value.coerceIn(0, 255).toByte())
        }

        val chromaWidth = (width + 1) / 2
        val chromaHeight = (height + 1) / 2
        val uPlane = output.dataU
        val vPlane = output.dataV
        for (y in 0 until chromaHeight) for (x in 0 until chromaWidth) {
            val px = x * 2
            val py = y * 2
            val ui = y * output.strideU + x
            val vi = y * output.strideV + x
            var u = (uPlane.get(ui).toInt() and 0xff) - 128
            var v = (vPlane.get(vi).toInt() and 0xff) - 128

            // Chroma is half-resolution. Blend makeup by the actual coverage
            // of all available pixels in this 2x2 block instead of sampling
            // only its top-left pixel, which caused coloured fringes outside lips.
            var samples = 0
            var lipCoverage = 0
            var eyeCoverage = 0
            var cheekCoverage = 0
            for (dy in 0..1) for (dx in 0..1) {
                val sx = px + dx
                val sy = py + dy
                if (sx >= width || sy >= height) continue
                val pixel = sy * width + sx
                samples++
                if (lips?.getOrNull(pixel) == true) lipCoverage++
                if (eyes?.getOrNull(pixel) == true) eyeCoverage++
                if (cheeks?.getOrNull(pixel) == true) cheekCoverage++
            }
            val lipWeight = if (samples == 0) 0.0 else lipCoverage.toDouble() / samples
            val eyeWeight = if (samples == 0) 0.0 else eyeCoverage.toDouble() / samples
            val cheekWeight = if (samples == 0) 0.0 else cheekCoverage.toDouble() / samples
            if (lipWeight > 0.0 && lipstick > 0.001) {
                u += (lipstick * 8.0 * lipWeight).roundToInt()
                v += (lipstick * 24.0 * lipWeight).roundToInt()
            }
            if (eyeWeight > 0.0 && eyeshadow > 0.001) {
                u += (eyeshadow * 7.0 * eyeWeight).roundToInt()
                v -= (eyeshadow * 5.0 * eyeWeight).roundToInt()
            }
            if (cheekWeight > 0.0 && blush > 0.001) {
                u += (blush * 5.0 * cheekWeight).roundToInt()
                v += (blush * 13.0 * cheekWeight).roundToInt()
            }
            uPlane.put(ui, (u + 128).coerceIn(0, 255).toByte())
            vPlane.put(vi, (v + 128).coerceIn(0, 255).toByte())
        }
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
        // A stronger edge-aware blend gives visible natural retouch without
        // averaging across eyes, lips, hairline, or high-contrast facial edges.
        val blend = amount * 0.72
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
        fade: Double,
        vignette: Double,
        grain: Double,
        highlights: Double,
        shadows: Double,
    ) {
        val yPlane = output.dataY
        val yStride = output.strideY
        for (y in 0 until height) {
            for (x in 0 until width) {
                val index = y * yStride + x
                val original = yPlane.get(index).toInt() and 0xff
                val luma = original.toDouble()
                val highlight = max(0.0, (luma - 150.0) / 105.0)
                val shadow = max(0.0, (128.0 - luma) / 128.0)
                val nx = (x + 0.5) / width * 2.0 - 1.0
                val ny = (y + 0.5) / height * 2.0 - 1.0
                val edge = ((nx * nx + ny * ny) / 2.0).coerceIn(0.0, 1.0)
                val vignetteFactor = 1.0 - vignette * edge * 0.72
                val fadeLift = fade * 26.0
                val tone = highlights * highlight * 30.0 + shadows * shadow * 26.0
                val hash = ((x * 73856093) xor (y * 19349663) xor (width * 83492791)) and 0xff
                val noise = ((hash / 255.0) - 0.5) * grain * 10.0
                val isFaceSkin = faceMask?.getOrNull(y * width + x) == true
                // Whitening and glow are beauty retouch, not scene filters.
                // Restrict them to the tracked skin mask so the background and
                // clothing retain their original exposure and colour.
                val skinWhitening = if (isFaceSkin) whitening * 13.0 else 0.0
                val skinGlow = if (isFaceSkin) highlight * glow * 12.0 else 0.0
                val adjusted = ((luma - 128.0) * contrast + 128.0 +
                    brightness * 255.0 + skinWhitening + skinGlow +
                    tone + fadeLift + noise) * vignetteFactor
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

    fun diagnostics(): Map<String, Any?> = mapOf(
        "hasFaceMask" to (skinMask != null),
        "hasFacialTransform" to (facialTransformMatrix != null),
        "facialTransformMatrix" to facialTransformMatrix?.toList(),
        "eyeBlinkLeft" to lastEyeBlinkLeft,
        "eyeBlinkRight" to lastEyeBlinkRight,
        "lastProcessingError" to lastProcessingError,
    )

    fun close() {
        if (closed) return
        closed = true
        try { landmarker.close() } catch (_: Throwable) {}
        skinMask = null
        lipMask = null
        eyeMask = null
        eyelinerMask = null
        cheekMask = null
        facialTransformMatrix = null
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
        private const val TAG = "ZOONL_BEAUTY"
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
