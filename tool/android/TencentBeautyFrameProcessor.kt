package com.zoonllive.zoonl_live

import android.content.Context
import android.graphics.Bitmap
import android.os.Handler
import android.os.HandlerThread
import android.util.Log
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLSurface
import com.cloudwebrtc.webrtc.video.LocalVideoTrack
import com.tencent.xmagic.XmagicApi
import com.tencent.xmagic.XmagicConstant
import com.tencent.xmagic.telicense.TELicenseCheck
import org.webrtc.JavaI420Buffer
import org.webrtc.VideoFrame
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference
import kotlin.math.roundToInt

/**
 * Tencent Xmagic S1-07 frame processor.
 *
 * The WebRTC source is I420. Frames are converted for Tencent Xmagic on one
 * owned EGL worker thread. The most recent processed I420 frame is retained
 * so transient processing overruns do not flash an unfiltered camera frame.
 */
class TencentBeautyFrameProcessor private constructor(
    private val context: Context,
    initialSettings: Map<String, Double>,
    initialFilterId: String,
) : LocalVideoTrack.ExternalVideoFrameProcessing {
    private val settings = AtomicReference(initialSettings.toMap())
    private val filterId = AtomicReference(initialFilterId)
    private val busy = AtomicBoolean(false)
    private val lastFrameLock = Any()
    private var lastProcessedBuffer: VideoFrame.I420Buffer? = null
    private val worker = HandlerThread("zoonl-tencent-xmagic-gl").apply { start() }
    private val handler = Handler(worker.looper)
    @Volatile private var closed = false
    @Volatile private var lastError: String? = null
    private var api: XmagicApi? = null
    private var eglDisplay: EGLDisplay = EGL14.EGL_NO_DISPLAY
    private var eglContext: EGLContext = EGL14.EGL_NO_CONTEXT
    private var eglSurface: EGLSurface = EGL14.EGL_NO_SURFACE
    private var firstFrame = true

    init {
        runOnWorker(20_000) {
            createEglContext()
            val resourceRoot = File(context.filesDir, "xmagic")
            if (!resourceRoot.exists()) resourceRoot.mkdirs()
            val copyResult = XmagicApi.addAiModeFilesFromAssets(context, resourceRoot.absolutePath)
            check(copyResult == 0) { "Tencent AI model resource copy failed: $copyResult" }
            copyAssetTree("lut", File(resourceRoot, "lut"))
            copyAssetTree("MotionRes", File(resourceRoot, "MotionRes"))
            copyAssetTree("light_material", File(resourceRoot, "light_material"))
            // Full S1-07 beauty/makeup materials and panel metadata must be
            // available under filesDir for Xmagic setEffect resource paths.
            listOf(
                "images",
                "beauty_panel",
                "panel_icon",
                "Light3DPlugin",
                "LightBodyPlugin",
                "LightCore",
                "LightHandPlugin",
                "LightSegmentPlugin",
            ).forEach { folder ->
                copyAssetTree(folder, File(resourceRoot, folder))
            }
            val instance = XmagicApi(
                context.applicationContext,
                XmagicConstant.EffectMode.NORMAL,
                resourceRoot.absolutePath,
            )
            val initCode = instance.initErrorCode
            check(initCode == 0 && instance.isInitialized) {
                "Tencent Xmagic initialization failed: $initCode"
            }
            check(instance.isSupportBeauty()) {
                "Tencent Xmagic beauty requires OpenGL ES 3.0 support on the active camera device."
            }
            instance.setXmagicLogLevel(android.util.Log.WARN)
            instance.onResume()
            api = instance
            applySettings(settings.get(), filterId.get())
        }
    }

    override fun onFrame(frame: VideoFrame): VideoFrame {
        if (closed || api == null) return frame
        if (!busy.compareAndSet(false, true)) return reuseLastProcessedFrame(frame) ?: frame
        var source: VideoFrame.I420Buffer? = null
        var bitmap: Bitmap? = null
        var deferredFrameCleanup = false
        try {
            val inputI420 = frame.buffer.toI420() ?: return frame
            source = inputI420
            val width = inputI420.width
            val height = inputI420.height
            val pixels = IntArray(width * height)
            val yPlane = inputI420.dataY
            val uPlane = inputI420.dataU
            val vPlane = inputI420.dataV
            for (y in 0 until height) {
                for (x in 0 until width) {
                    val yy = (yPlane.get(y * inputI420.strideY + x).toInt() and 255) - 16
                    val uu = (uPlane.get((y / 2) * inputI420.strideU + x / 2).toInt() and 255) - 128
                    val vv = (vPlane.get((y / 2) * inputI420.strideV + x / 2).toInt() and 255) - 128
                    val c = yy.coerceAtLeast(0)
                    val r = (1.164 * c + 1.596 * vv).roundToInt().coerceIn(0, 255)
                    val g = (1.164 * c - 0.392 * uu - 0.813 * vv).roundToInt().coerceIn(0, 255)
                    val b = (1.164 * c + 2.017 * uu).roundToInt().coerceIn(0, 255)
                    pixels[y * width + x] = -0x1000000 or (r shl 16) or (g shl 8) or b
                }
            }
            val frameBitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            frameBitmap.setPixels(pixels, 0, width, 0, 0, width, height)
            bitmap = frameBitmap
            val inputBitmap = frameBitmap
            val latch = CountDownLatch(1)
            val outputRef = AtomicReference<Bitmap?>()
            val errorRef = AtomicReference<Throwable?>()
            handler.post {
                try {
                    applyInputOrientation(frame.rotation)
                    val output = api?.process(inputBitmap, firstFrame)
                        ?: throw IllegalStateException("Tencent Xmagic API is unavailable.")
                    firstFrame = false
                    outputRef.set(output)
                } catch (error: Throwable) {
                    errorRef.set(error)
                } finally {
                    latch.countDown()
                }
            }
            if (!latch.await(120, TimeUnit.MILLISECONDS)) {
                deferredFrameCleanup = true
                handler.post {
                    outputRef.get()?.let { if (it !== inputBitmap && !it.isRecycled) it.recycle() }
                    if (!inputBitmap.isRecycled) inputBitmap.recycle()
                    busy.set(false)
                }
                bitmap = null
                lastError = "Tencent frame processing exceeded the real-time frame budget."
                return reuseLastProcessedFrame(frame) ?: frame
            }
            errorRef.get()?.let { throw it }
            val outputBitmap = outputRef.get() ?: return frame
            val outputPixels = IntArray(width * height)
            outputBitmap.getPixels(outputPixels, 0, width, 0, 0, width, height)
            val output = JavaI420Buffer.allocate(width, height)
            try {
                val outY = output.dataY
                val outU = output.dataU
                val outV = output.dataV
                for (y in 0 until height) {
                    for (x in 0 until width) {
                        val color = outputPixels[y * width + x]
                        val r = (color shr 16) and 255
                        val g = (color shr 8) and 255
                        val b = color and 255
                        val yy = ((66 * r + 129 * g + 25 * b + 128) shr 8) + 16
                        outY.put(y * output.strideY + x, yy.coerceIn(0, 255).toByte())
                    }
                }
                val cw = (width + 1) / 2
                val ch = (height + 1) / 2
                for (y in 0 until ch) {
                    for (x in 0 until cw) {
                        var sumU = 0
                        var sumV = 0
                        var count = 0
                        for (dy in 0..1) for (dx in 0..1) {
                            val px = x * 2 + dx
                            val py = y * 2 + dy
                            if (px >= width || py >= height) continue
                            val color = outputPixels[py * width + px]
                            val r = (color shr 16) and 255
                            val g = (color shr 8) and 255
                            val b = color and 255
                            sumU += ((-38 * r - 74 * g + 112 * b + 128) shr 8) + 128
                            sumV += ((112 * r - 94 * g - 18 * b + 128) shr 8) + 128
                            count++
                        }
                        outU.put(y * output.strideU + x, (sumU / count).coerceIn(0, 255).toByte())
                        outV.put(y * output.strideV + x, (sumV / count).coerceIn(0, 255).toByte())
                    }
                }
                lastError = null
                cacheProcessedBuffer(output)
                return VideoFrame(output, frame.rotation, frame.timestampNs)
            } catch (error: Throwable) {
                output.release()
                throw error
            } finally {
                if (outputBitmap !== bitmap && !outputBitmap.isRecycled) outputBitmap.recycle()
            }
        } catch (error: Throwable) {
            lastError = "Tencent Xmagic frame failed: ${error.javaClass.simpleName}: ${error.message}"
            Log.e(TAG, lastError ?: "Tencent Xmagic frame error", error)
            return reuseLastProcessedFrame(frame) ?: frame
        } finally {
            source?.release()
            bitmap?.let { if (!it.isRecycled) it.recycle() }
            if (!deferredFrameCleanup) busy.set(false)
        }
    }


    private var lastAppliedRotation = -1

    private fun applyInputOrientation(rotation: Int) {
        if (rotation == lastAppliedRotation) return
        val instance = api ?: return
        val method = instance.javaClass.methods.firstOrNull {
            it.name == "setImageOrientation" && it.parameterTypes.size == 1 &&
                it.parameterTypes[0].isEnum
        }
        if (method == null) {
            Log.w(TAG, "Tencent SDK setImageOrientation API is unavailable; camera rotation=$rotation")
            lastAppliedRotation = rotation
            return
        }
        val normalized = ((rotation % 360) + 360) % 360
        val expected = "ROTATION_${(360 - normalized) % 360}"
        val enumValue = method.parameterTypes[0].enumConstants?.firstOrNull {
            (it as? Enum<*>)?.name == expected
        }
        if (enumValue == null) {
            Log.w(TAG, "Tencent SDK has no orientation $expected")
            return
        }
        method.invoke(instance, enumValue)
        lastAppliedRotation = rotation
    }

    private fun reuseLastProcessedFrame(frame: VideoFrame): VideoFrame? {
        synchronized(lastFrameLock) {
            val cached = lastProcessedBuffer ?: return null
            cached.retain()
            return VideoFrame(cached, frame.rotation, frame.timestampNs)
        }
    }

    private fun cacheProcessedBuffer(buffer: VideoFrame.I420Buffer) {
        synchronized(lastFrameLock) {
            buffer.retain()
            val previous = lastProcessedBuffer
            lastProcessedBuffer = buffer
            previous?.release()
        }
    }

    fun updateSettings(next: Map<String, Double>, nextFilterId: String) {
        runOnWorker(5_000) {
            settings.set(next.toMap())
            filterId.set(nextFilterId)
            applySettings(settings.get(), filterId.get())
            // Tencent requires a reset on the first frame after makeup,
            // partition, and animated-effect changes.
            firstFrame = true
            lastError = null
        }
    }

    fun applyEffect(
        effectName: String,
        effectValue: Int,
        resourcePath: String?,
        extraInfo: Map<String, String>?,
        materialHint: String?,
    ) {
        require(effectName.isNotBlank()) { "Tencent effect name is empty." }
        runOnWorker(5_000) {
            val resolvedPath = resourcePath ?: materialHint?.let { findMaterial(it)?.absolutePath }
            if (materialHint != null && resolvedPath == null && effectValue > 0) {
                throw IllegalStateException("Tencent makeup material was not found: $materialHint")
            }
            val engine = api ?: throw IllegalStateException("Tencent Xmagic API is unavailable.")
            engine.setEffect(effectName, effectValue, resolvedPath, extraInfo)
            // Force Tencent to initialize newly selected makeup/lens/motion
            // materials on the next frame instead of reusing the old pass.
            firstFrame = true
            lastError = null
        }
    }

    fun onHostResume() {
        handler.post { api?.onResume() }
    }

    fun onHostPause() {
        handler.post { api?.onPause() }
    }

    private fun findMaterial(hint: String): File? {
        val root = File(context.filesDir, "xmagic/images")
        if (!root.exists()) return null
        return root.walkTopDown().firstOrNull {
            it.isFile && it.extension.lowercase() in setOf("png", "jpg", "jpeg") &&
                it.nameWithoutExtension.contains(hint, ignoreCase = true)
        }
    }

    fun availableFilters(): List<Map<String, String>> {
        val root = File(context.filesDir, "xmagic/lut")
        if (!root.exists()) return emptyList()
        return root.walkTopDown()
            .filter { it.isFile && it.extension.lowercase() in setOf("png", "jpg", "jpeg") }
            .map { file ->
                val id = file.relativeTo(root).invariantSeparatorsPath.substringBeforeLast('.')
                val name = file.nameWithoutExtension.replace(Regex("([a-z])([A-Z])"), "\$1 \$2")
                    .replace('_', ' ').replace('-', ' ').trim()
                mapOf("id" to id, "name" to name)
            }
            .sortedBy { it["name"]?.lowercase() ?: "" }
            .toList()
    }

    private fun applySettings(values: Map<String, Double>, selectedFilterId: String) {
        val engine = api ?: return
        fun level(key: String, default: Double = 0.0) =
            ((values[key] ?: default).coerceIn(0.0, 1.0) * 100.0).roundToInt()
        engine.setEffect(XmagicConstant.BeautyConstant.BEAUTY_SMOOTH, level("smoothing", 0.45), null, null)
        engine.setEffect(XmagicConstant.BeautyConstant.BEAUTY_WHITEN, level("whitening", 0.18), null, null)
        engine.setEffect(XmagicConstant.BeautyConstant.BEAUTY_SKIN_HIGHLIGHT, level("glow", 0.2), null, null)
        engine.setEffect(XmagicConstant.BeautyConstant.BEAUTY_IMAGE_WARMTH, (((values["warmth"] ?: 0.0).coerceIn(-1.0, 1.0)) * 100).roundToInt(), null, null)
        engine.setEffect(XmagicConstant.BeautyConstant.BEAUTY_IMAGE_BRIGHTNESS, (((values["brightness"] ?: 0.0).coerceIn(-0.5, 0.5)) * 100).roundToInt(), null, null)
        engine.setEffect(XmagicConstant.BeautyConstant.BEAUTY_IMAGE_TINT, (((values["tint"] ?: 0.0).coerceIn(-1.0, 1.0)) * 100).roundToInt(), null, null)
        engine.setEffect(XmagicConstant.BeautyConstant.BEAUTY_EYE_LIGHTEN, level("eyeBrightness"), null, null)

        // Flutter already sends these makeup controls, but the previous
        // adapter never forwarded them to Tencent Xmagic.
        applyMakeupMaterial(engine, XmagicConstant.BeautyConstant.BEAUTY_MOUTH_LIPSTICK,
            level("lipstick"), listOf("lips_", "lipstick"))
        applyMakeupMaterial(engine, XmagicConstant.BeautyConstant.BEAUTY_FACE_RED_CHEEK,
            level("blush"), listOf("saihong_", "blush", "red_cheek"))
        applyMakeupMaterial(engine, "beauty.faceFeatureEyesMakeup.eyeShadow",
            level("eyeshadow"), listOf("eyes_makeup_eye_shadow_", "eyeshadow"))
        applyMakeupMaterial(engine, "beauty.faceFeatureEyesMakeup.eyeLiner",
            level("eyeliner"), listOf("eyes_makeup_eye_liner_", "eyeliner"))

        engine.setEffect(XmagicConstant.BeautyConstant.BEAUTY_CONTRAST,
            (((values["contrast"] ?: 1.0) - 1.0).coerceIn(-1.0, 1.0) * 100).roundToInt(), null, null)
        engine.setEffect(XmagicConstant.BeautyConstant.BEAUTY_SATURATION,
            (((values["saturation"] ?: 1.0) - 1.0).coerceIn(-1.0, 1.0) * 100).roundToInt(), null, null)
        val filterPath = findLut(selectedFilterId)
        if (filterPath != null && level("filterIntensity") > 0) {
            engine.setEffect(XmagicConstant.EffectName.EFFECT_LUT, level("filterIntensity"),
                filterPath, null)
        } else {
            engine.setEffect(XmagicConstant.EffectName.EFFECT_LUT, 0, null, null)
        }
    }

    private fun applyMakeupMaterial(
        engine: XmagicApi,
        effectName: String,
        intensity: Int,
        filenameHints: List<String>,
    ) {
        if (intensity <= 0) {
            engine.setEffect(effectName, 0, null, null)
            return
        }
        val material = findBeautyMaterial(filenameHints)
        if (material == null) {
            Log.w(TAG, "Tencent makeup material not installed for " + effectName +
                "; checked " + filenameHints.joinToString() + ".")
            engine.setEffect(effectName, 0, null, null)
            return
        }
        engine.setEffect(effectName, intensity, material.absolutePath, null)
    }

    private fun findBeautyMaterial(filenameHints: List<String>): File? {
        val root = File(context.filesDir, "xmagic/images/beauty")
        if (!root.exists()) return null
        val hints = filenameHints.map { it.lowercase() }
        return root.walkTopDown()
            .filter { it.isFile && it.extension.lowercase() in setOf("png", "jpg", "jpeg") }
            .firstOrNull { file ->
                val name = file.nameWithoutExtension.lowercase()
                hints.any { hint -> name.startsWith(hint) || name.contains(hint) }
            }
    }

    private fun findLut(filter: String?): String? {
        if (filter.isNullOrBlank() || filter.equals("natural", true) || filter.equals("original", true)) return null
        val root = File(context.filesDir, "xmagic/lut")
        if (!root.exists()) return null
        val exact = root.walkTopDown().firstOrNull {
            it.isFile && it.extension.lowercase() in setOf("png", "jpg", "jpeg") &&
                it.relativeTo(root).invariantSeparatorsPath.substringBeforeLast('.') == filter
        }
        return (exact ?: root.walkTopDown().firstOrNull {
            it.isFile && it.extension.lowercase() in setOf("png", "jpg", "jpeg") &&
                it.nameWithoutExtension.equals(filter, ignoreCase = true)
        })?.absolutePath
    }

    private fun copyAssetTree(assetPath: String, destination: File) {
        // Optional SDK resource folders are absent in some S1-07 package layouts.
        // A missing folder must be skipped rather than treated as a file.
        val children = context.assets.list(assetPath) ?: return
        if (children.isEmpty()) {
            try {
                destination.parentFile?.mkdirs()
                context.assets.open(assetPath).use { input ->
                    destination.outputStream().use { output -> input.copyTo(output) }
                }
            } catch (error: Exception) {
                Log.w(TAG, "Skipping unavailable Tencent resource: $assetPath", error)
            }
            return
        }
        destination.mkdirs()
        for (child in children) copyAssetTree("$assetPath/$child", File(destination, child))
    }

    private fun createEglContext() {
        eglDisplay = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
        check(eglDisplay != EGL14.EGL_NO_DISPLAY) { "Unable to obtain EGL display." }
        val versions = IntArray(2)
        check(EGL14.eglInitialize(eglDisplay, versions, 0, versions, 1)) { "Unable to initialize EGL." }
        val attributes = intArrayOf(
            EGL14.EGL_RED_SIZE, 8, EGL14.EGL_GREEN_SIZE, 8, EGL14.EGL_BLUE_SIZE, 8,
            EGL14.EGL_ALPHA_SIZE, 8,
            // Tencent face beauty/AI retouch requires an OpenGL ES 3.0 context.
            EGL14.EGL_RENDERABLE_TYPE, 0x0040, EGL14.EGL_SURFACE_TYPE, EGL14.EGL_PBUFFER_BIT,
            EGL14.EGL_NONE,
        )
        val configs = arrayOfNulls<EGLConfig>(1)
        val count = IntArray(1)
        check(EGL14.eglChooseConfig(eglDisplay, attributes, 0, configs, 0, 1, count, 0) && count[0] > 0) {
            "Unable to choose an OpenGL ES 3.0 EGL config for Tencent Beauty."
        }
        val contextAttributes = intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 3, EGL14.EGL_NONE)
        eglContext = EGL14.eglCreateContext(eglDisplay, configs[0], EGL14.EGL_NO_CONTEXT, contextAttributes, 0)
        check(eglContext != EGL14.EGL_NO_CONTEXT) { "Unable to create EGL context." }
        val surfaceAttributes = intArrayOf(EGL14.EGL_WIDTH, 1, EGL14.EGL_HEIGHT, 1, EGL14.EGL_NONE)
        eglSurface = EGL14.eglCreatePbufferSurface(eglDisplay, configs[0], surfaceAttributes, 0)
        check(eglSurface != EGL14.EGL_NO_SURFACE) { "Unable to create EGL pbuffer." }
        check(EGL14.eglMakeCurrent(eglDisplay, eglSurface, eglSurface, eglContext)) {
            "Unable to make Tencent EGL context current."
        }
    }

    private fun <T> runOnWorker(timeoutMs: Long, block: () -> T): T {
        val latch = CountDownLatch(1)
        val value = AtomicReference<T?>()
        val error = AtomicReference<Throwable?>()
        handler.post {
            try { value.set(block()) } catch (t: Throwable) { error.set(t) } finally { latch.countDown() }
        }
        check(latch.await(timeoutMs, TimeUnit.MILLISECONDS)) { "Tencent worker initialization timed out." }
        error.get()?.let { throw IllegalStateException("Tencent worker initialization failed.", it) }
        @Suppress("UNCHECKED_CAST")
        return value.get() as T
    }

    fun close() {
        if (closed) return
        closed = true
        try {
            runOnWorker(5_000) {
                api?.onPause()
                api?.onDestroy()
                api = null
                synchronized(lastFrameLock) {
                    lastProcessedBuffer?.release()
                    lastProcessedBuffer = null
                }
                if (eglDisplay != EGL14.EGL_NO_DISPLAY) {
                    EGL14.eglMakeCurrent(eglDisplay, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT)
                    if (eglSurface != EGL14.EGL_NO_SURFACE) EGL14.eglDestroySurface(eglDisplay, eglSurface)
                    if (eglContext != EGL14.EGL_NO_CONTEXT) EGL14.eglDestroyContext(eglDisplay, eglContext)
                    EGL14.eglTerminate(eglDisplay)
                }
            }
        } catch (error: Throwable) {
            Log.e(TAG, "Tencent Xmagic shutdown failed: ${error.message}", error)
        } finally {
            worker.quitSafely()
        }
    }

    companion object {
        private const val TAG = "ZOONL_TENCENT_BEAUTY"

        fun authorize(context: Context): Boolean {
            val key = BuildConfig.TENCENT_BEAUTY_LICENSE_KEY
            val url = BuildConfig.TENCENT_BEAUTY_LICENSE_URL
            check(key.isNotBlank() && url.isNotBlank()) { "Tencent Beauty license configuration is missing." }
            val latch = CountDownLatch(1)
            val resultCode = AtomicReference<Int?>()
            val detail = AtomicReference<String?>()
            TELicenseCheck.getInstance().setTELicense(
                context.applicationContext, url, key,
            ) { code, message ->
                resultCode.set(code)
                detail.set(message)
                latch.countDown()
            }
            check(latch.await(30, TimeUnit.SECONDS)) { "Tencent Beauty license verification timed out." }
            check(resultCode.get() == 0) {
                "Tencent Beauty license verification failed (${resultCode.get()}): ${detail.get()}"
            }
            return true
        }

        fun create(context: Context, settings: Map<String, Double>, filterId: String): TencentBeautyFrameProcessor {
            authorize(context)
            return TencentBeautyFrameProcessor(context.applicationContext, settings, filterId)
        }
    }
}
