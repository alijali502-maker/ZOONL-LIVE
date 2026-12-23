package com.zoonllive.zoonl_live

import android.content.Context
import android.opengl.GLES30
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
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference
import kotlin.math.roundToInt

/**
 * Tencent Xmagic S1-07 frame processor.
 *
 * The WebRTC source is I420. It is converted to an RGBA texture in the
 * processor's owned EGL context, passed through Tencent's texture API, and
 * converted back to I420 for LiveKit. Xmagic and all GL resources stay on
 * the same worker thread and EGL context.
 */
class TencentBeautyFrameProcessor private constructor(
    private val context: Context,
    initialSettings: Map<String, Double>,
    initialFilterId: String,
) : LocalVideoTrack.ExternalVideoFrameProcessing {
    private val settings = AtomicReference(initialSettings.toMap())
    private val filterId = AtomicReference(initialFilterId)
    private val busy = AtomicBoolean(false)
    private val worker = HandlerThread("zoonl-tencent-xmagic-gl").apply { start() }
    private val handler = Handler(worker.looper)
    @Volatile private var closed = false
    @Volatile private var lastError: String? = null
    private var api: XmagicApi? = null
    private var eglDisplay: EGLDisplay = EGL14.EGL_NO_DISPLAY
    private var eglContext: EGLContext = EGL14.EGL_NO_CONTEXT
    private var eglSurface: EGLSurface = EGL14.EGL_NO_SURFACE
    private var firstFrame = true
    private var lastAppliedRotation = -1
    private var yuvProgram = 0
    private var yTexture = 0
    private var uTexture = 0
    private var vTexture = 0
    private var inputTexture = 0
    private var frameBuffer = 0
    private var textureWidth = 0
    private var textureHeight = 0
    private var chromaWidth = 0
    private var chromaHeight = 0
    // Reuse packed camera planes between frames to avoid allocating three large
    // arrays on every callback and triggering GC pauses during live preview.
    private var yFrameBytes = ByteArray(0)
    private var uFrameBytes = ByteArray(0)
    private var vFrameBytes = ByteArray(0)
    private lateinit var yUpload: ByteBuffer
    private lateinit var uUpload: ByteBuffer
    private lateinit var vUpload: ByteBuffer
    private lateinit var rgbaReadback: ByteBuffer
    private lateinit var positions: FloatBuffer
    private lateinit var textureCoordinates: FloatBuffer
    // Track material identity so intensity drags do not reset Xmagic on
    // every slider tick. Reset only when a new material is first activated.
    private val activeEffectResources = mutableMapOf<String, String>()

    init {
        runOnWorker(20_000) {
            createEglContext()
            createYuvTexturePipeline()
            val resourceRoot = File(context.filesDir, "xmagic")
            if (!resourceRoot.exists()) resourceRoot.mkdirs()
            val copyResult = XmagicApi.addAiModeFilesFromAssets(context, resourceRoot.absolutePath)
            check(copyResult == 0) { "Tencent AI model resource copy failed: $copyResult" }
            copyAssetTree("lut", File(resourceRoot, "light_material/lut"))
            copyAssetTree("MotionRes", File(resourceRoot, "MotionRes"))
            copyAssetTree("light_material", File(resourceRoot, "light_material"))
            // Full S1-07 beauty/makeup materials and panel metadata must be
            // available under filesDir for Xmagic setEffect resource paths.
            listOf(
                "images",
                "beauty_panel",
                "panel_icon",
                "makeup",
                "light_makeup",
                "segmentation",
                "beauty_body",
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
        // Never replay a stale processed frame: it looks like a frozen camera.
        // If Xmagic is still processing the previous frame, pass this live frame through.
        if (!busy.compareAndSet(false, true)) return frame
        var source: VideoFrame.I420Buffer? = null
        var deferredFrameCleanup = false
        try {
            val input = frame.buffer.toI420() ?: return frame
            source = input
            val width = input.width
            val height = input.height
            val yWidth = width
            val yHeight = height
            val cWidth = (width + 1) / 2
            val cHeight = (height + 1) / 2

            if (yFrameBytes.size != yWidth * yHeight) yFrameBytes = ByteArray(yWidth * yHeight)
            if (uFrameBytes.size != cWidth * cHeight) uFrameBytes = ByteArray(cWidth * cHeight)
            if (vFrameBytes.size != cWidth * cHeight) vFrameBytes = ByteArray(cWidth * cHeight)
            val yBytes = yFrameBytes
            val uBytes = uFrameBytes
            val vBytes = vFrameBytes
            val yPlane = input.dataY
            val uPlane = input.dataU
            val vPlane = input.dataV
            for (row in 0 until yHeight) {
                val sourceOffset = row * input.strideY
                val targetOffset = row * yWidth
                for (column in 0 until yWidth) {
                    yBytes[targetOffset + column] = yPlane.get(sourceOffset + column)
                }
            }
            for (row in 0 until cHeight) {
                val sourceOffsetU = row * input.strideU
                val sourceOffsetV = row * input.strideV
                val targetOffset = row * cWidth
                for (column in 0 until cWidth) {
                    uBytes[targetOffset + column] = uPlane.get(sourceOffsetU + column)
                    vBytes[targetOffset + column] = vPlane.get(sourceOffsetV + column)
                }
            }

            val latch = CountDownLatch(1)
            val outputRef = AtomicReference<VideoFrame?>()
            val colorFallbackRef = AtomicReference<VideoFrame?>()
            val errorRef = AtomicReference<Throwable?>()
            val abandoned = AtomicBoolean(false)
            handler.post {
                var produced: VideoFrame? = null
                var colorFallback: VideoFrame? = null
                try {
                    applyInputOrientation(frame.rotation)
                    uploadAndRenderYuv(yBytes, uBytes, vBytes, width, height)
                    // ZOONL-authored colour looks are rendered in our own GPU
                    // shader before Tencent. Keep this colour-corrected frame as
                    // a safe fallback if Xmagic's face model takes longer than
                    // one camera frame interval.
                    val colorResult = readTextureToI420(inputTexture, width, height)
                    colorFallback = VideoFrame(colorResult, frame.rotation, frame.timestampNs)
                    if (abandoned.get()) {
                        colorFallback?.release()
                        colorFallback = null
                    } else {
                        colorFallbackRef.set(colorFallback)
                        colorFallback = null
                        if (abandoned.get()) colorFallbackRef.getAndSet(null)?.release()
                    }
                    val processedTexture = api?.process(inputTexture, width, height)
                        ?: throw IllegalStateException("Tencent Xmagic texture processor is unavailable.")
                    val result = readTextureToI420(processedTexture, width, height)
                    firstFrame = false
                    produced = VideoFrame(result, frame.rotation, frame.timestampNs)
                    if (abandoned.get()) {
                        produced?.release()
                        produced = null
                    } else {
                        outputRef.set(produced)
                        produced = null
                        if (abandoned.get()) outputRef.getAndSet(null)?.release()
                    }
                } catch (error: Throwable) {
                    errorRef.set(error)
                } finally {
                    colorFallback?.release()
                    produced?.release()
                    latch.countDown()
                }
            }
            // Xmagic can exceed real-time on mid-range phones. Return a fresh,
            // colour-corrected frame rather than the untouched camera frame or
            // a stale cached image; the preview remains live and selected looks
            // still visibly apply while face retouch catches up.
            if (!latch.await(28, TimeUnit.MILLISECONDS)) {
                abandoned.set(true)
                outputRef.getAndSet(null)?.release()
                deferredFrameCleanup = true
                handler.post { busy.set(false) }
                val fallback = colorFallbackRef.getAndSet(null)
                lastError = "Tencent face processing exceeded 28 ms; ZOONL GPU colour look retained."
                return fallback ?: frame
            }
            val nativeError = errorRef.get()
            if (nativeError != null) {
                val fallback = colorFallbackRef.getAndSet(null)
                lastError = "Tencent face processing failed; ZOONL colour look is active: ${nativeError.message}"
                Log.w(TAG, lastError ?: "Tencent face processing failed", nativeError)
                if (fallback != null) return fallback
                throw nativeError
            }
            colorFallbackRef.getAndSet(null)?.release()
            val output = outputRef.get() ?: return frame
            lastError = null
            return output
        } catch (error: Throwable) {
            lastError = "Tencent Xmagic frame failed: ${error.javaClass.simpleName}: ${error.message}"
            Log.e(TAG, lastError ?: "Tencent Xmagic frame error", error)
            return frame
        } finally {
            source?.release()
            if (!deferredFrameCleanup) busy.set(false)
        }
    }

    private fun createYuvTexturePipeline() {
        val vertexShader = """
            #version 300 es
            in vec2 aPosition;
            in vec2 aTexCoord;
            out vec2 vTexCoord;
            void main() {
                gl_Position = vec4(aPosition, 0.0, 1.0);
                vTexCoord = aTexCoord;
            }
        """.trimIndent()
        val fragmentShader = """
            #version 300 es
            precision highp float;
            in vec2 vTexCoord;
            uniform sampler2D uY;
            uniform sampler2D uU;
            uniform sampler2D uV;
            uniform float uSaturation;
            uniform float uContrast;
            uniform float uWarmth;
            uniform float uBrightness;
            uniform float uTint;
            uniform float uFade;
            out vec4 outColor;
            void main() {
                float y = texture(uY, vTexCoord).r * 255.0 - 16.0;
                float u = texture(uU, vTexCoord).r * 255.0 - 128.0;
                float v = texture(uV, vTexCoord).r * 255.0 - 128.0;
                y = max(y, 0.0);
                vec3 rgb = vec3(
                    (1.164 * y + 1.596 * v) / 255.0,
                    (1.164 * y - 0.392 * u - 0.813 * v) / 255.0,
                    (1.164 * y + 2.017 * u) / 255.0
                );
                float luma = dot(rgb, vec3(0.299, 0.587, 0.114));
                rgb = mix(vec3(luma), rgb, uSaturation);
                rgb = (rgb - vec3(0.5)) * uContrast + vec3(0.5);
                rgb.r += uWarmth + uTint * 0.12;
                rgb.b -= uWarmth + uTint * 0.12;
                rgb.g += uTint * 0.035;
                rgb += vec3(uBrightness);
                rgb = mix(rgb, vec3(0.5), uFade);
                outColor = vec4(clamp(rgb, 0.0, 1.0), 1.0);
            }
        """.trimIndent()
        fun compile(type: Int, source: String): Int {
            val shader = GLES30.glCreateShader(type)
            check(shader != 0) { "Unable to create YUV conversion shader." }
            GLES30.glShaderSource(shader, source)
            GLES30.glCompileShader(shader)
            val status = IntArray(1)
            GLES30.glGetShaderiv(shader, GLES30.GL_COMPILE_STATUS, status, 0)
            if (status[0] == 0) {
                val message = GLES30.glGetShaderInfoLog(shader)
                GLES30.glDeleteShader(shader)
                throw IllegalStateException("YUV conversion shader compilation failed: $message")
            }
            return shader
        }
        val vertex = compile(GLES30.GL_VERTEX_SHADER, vertexShader)
        val fragment = compile(GLES30.GL_FRAGMENT_SHADER, fragmentShader)
        yuvProgram = GLES30.glCreateProgram()
        GLES30.glAttachShader(yuvProgram, vertex)
        GLES30.glAttachShader(yuvProgram, fragment)
        GLES30.glLinkProgram(yuvProgram)
        val linkStatus = IntArray(1)
        GLES30.glGetProgramiv(yuvProgram, GLES30.GL_LINK_STATUS, linkStatus, 0)
        GLES30.glDeleteShader(vertex)
        GLES30.glDeleteShader(fragment)
        check(linkStatus[0] == 1) {
            "YUV conversion program link failed: ${GLES30.glGetProgramInfoLog(yuvProgram)}"
        }
        val textureIds = IntArray(4)
        GLES30.glGenTextures(4, textureIds, 0)
        yTexture = textureIds[0]
        uTexture = textureIds[1]
        vTexture = textureIds[2]
        inputTexture = textureIds[3]
        val fboIds = IntArray(1)
        GLES30.glGenFramebuffers(1, fboIds, 0)
        frameBuffer = fboIds[0]
        listOf(yTexture, uTexture, vTexture, inputTexture).forEach { texture ->
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, texture)
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_MIN_FILTER, GLES30.GL_LINEAR)
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_MAG_FILTER, GLES30.GL_LINEAR)
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_WRAP_S, GLES30.GL_CLAMP_TO_EDGE)
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_WRAP_T, GLES30.GL_CLAMP_TO_EDGE)
        }
        check(inputTexture != 0 && frameBuffer != 0) {
            "Android GLES did not allocate the Tencent input texture/framebuffer handles."
        }
        // Some Android GPU drivers reject RGBA8 as a texture attachment even
        // when they expose GLES 3.0. Try the sized format first, then the
        // universally supported RGBA/UNSIGNED_BYTE format, and validate the
        // FBO every time the camera resolution changes.
        allocateInputTexture(1, 1)
        val positionData = floatArrayOf(-1f, -1f, 1f, -1f, -1f, 1f, 1f, 1f)
        val textureData = floatArrayOf(0f, 0f, 1f, 0f, 0f, 1f, 1f, 1f)
        positions = ByteBuffer.allocateDirect(positionData.size * 4)
            .order(ByteOrder.nativeOrder()).asFloatBuffer().apply { put(positionData); position(0) }
        textureCoordinates = ByteBuffer.allocateDirect(textureData.size * 4)
            .order(ByteOrder.nativeOrder()).asFloatBuffer().apply { put(textureData); position(0) }
    }

    private fun ensureTextureBuffers(width: Int, height: Int) {
        val cw = (width + 1) / 2
        val ch = (height + 1) / 2
        if (textureWidth == width && textureHeight == height) return
        textureWidth = width
        textureHeight = height
        chromaWidth = cw
        chromaHeight = ch
        yUpload = ByteBuffer.allocateDirect(width * height).order(ByteOrder.nativeOrder())
        uUpload = ByteBuffer.allocateDirect(cw * ch).order(ByteOrder.nativeOrder())
        vUpload = ByteBuffer.allocateDirect(cw * ch).order(ByteOrder.nativeOrder())
        rgbaReadback = ByteBuffer.allocateDirect(width * height * 4).order(ByteOrder.nativeOrder())
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, yTexture)
        GLES30.glTexImage2D(GLES30.GL_TEXTURE_2D, 0, GLES30.GL_R8, width, height, 0, GLES30.GL_RED, GLES30.GL_UNSIGNED_BYTE, null)
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, uTexture)
        GLES30.glTexImage2D(GLES30.GL_TEXTURE_2D, 0, GLES30.GL_R8, cw, ch, 0, GLES30.GL_RED, GLES30.GL_UNSIGNED_BYTE, null)
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, vTexture)
        GLES30.glTexImage2D(GLES30.GL_TEXTURE_2D, 0, GLES30.GL_R8, cw, ch, 0, GLES30.GL_RED, GLES30.GL_UNSIGNED_BYTE, null)
        allocateInputTexture(width, height)
    }

    private fun allocateInputTexture(width: Int, height: Int) {
        // Clear errors left by unrelated driver calls so the diagnostic below
        // reports the actual texture/FBO allocation failure.
        while (GLES30.glGetError() != GLES30.GL_NO_ERROR) { }
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, inputTexture)
        val formats = intArrayOf(GLES30.GL_RGBA8, GLES30.GL_RGBA)
        var lastFailure = "unknown framebuffer status"
        for (internalFormat in formats) {
            while (GLES30.glGetError() != GLES30.GL_NO_ERROR) { }
            GLES30.glTexImage2D(
                GLES30.GL_TEXTURE_2D, 0, internalFormat,
                width, height, 0, GLES30.GL_RGBA, GLES30.GL_UNSIGNED_BYTE, null,
            )
            val textureError = GLES30.glGetError()
            if (textureError != GLES30.GL_NO_ERROR) {
                lastFailure = "texture allocation GL error 0x${Integer.toHexString(textureError)}"
                continue
            }
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, frameBuffer)
            GLES30.glFramebufferTexture2D(
                GLES30.GL_FRAMEBUFFER, GLES30.GL_COLOR_ATTACHMENT0,
                GLES30.GL_TEXTURE_2D, inputTexture, 0,
            )
            val status = GLES30.glCheckFramebufferStatus(GLES30.GL_FRAMEBUFFER)
            val framebufferError = GLES30.glGetError()
            if (status == GLES30.GL_FRAMEBUFFER_COMPLETE && framebufferError == GLES30.GL_NO_ERROR) {
                GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, 0)
                return
            }
            lastFailure = "FBO status 0x${Integer.toHexString(status)}, GL error 0x${Integer.toHexString(framebufferError)}"
        }
        GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, 0)
        throw IllegalStateException(
            "Tencent input texture framebuffer unavailable at ${width}x${height}: $lastFailure; " +
                "renderer=${GLES30.glGetString(GLES30.GL_RENDERER)}, version=${GLES30.glGetString(GLES30.GL_VERSION)}"
        )
    }

    private fun uploadAndRenderYuv(y: ByteArray, u: ByteArray, v: ByteArray, width: Int, height: Int) {
        ensureTextureBuffers(width, height)
        yUpload.clear(); yUpload.put(y); yUpload.position(0)
        uUpload.clear(); uUpload.put(u); uUpload.position(0)
        vUpload.clear(); vUpload.put(v); vUpload.position(0)
        GLES30.glPixelStorei(GLES30.GL_UNPACK_ALIGNMENT, 1)
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, yTexture)
        GLES30.glTexSubImage2D(GLES30.GL_TEXTURE_2D, 0, 0, 0, width, height, GLES30.GL_RED, GLES30.GL_UNSIGNED_BYTE, yUpload)
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, uTexture)
        GLES30.glTexSubImage2D(GLES30.GL_TEXTURE_2D, 0, 0, 0, chromaWidth, chromaHeight, GLES30.GL_RED, GLES30.GL_UNSIGNED_BYTE, uUpload)
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, vTexture)
        GLES30.glTexSubImage2D(GLES30.GL_TEXTURE_2D, 0, 0, 0, chromaWidth, chromaHeight, GLES30.GL_RED, GLES30.GL_UNSIGNED_BYTE, vUpload)

        GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, frameBuffer)
        GLES30.glFramebufferTexture2D(GLES30.GL_FRAMEBUFFER, GLES30.GL_COLOR_ATTACHMENT0, GLES30.GL_TEXTURE_2D, inputTexture, 0)
        GLES30.glViewport(0, 0, width, height)
        GLES30.glUseProgram(yuvProgram)
        val positionLocation = GLES30.glGetAttribLocation(yuvProgram, "aPosition")
        val textureLocation = GLES30.glGetAttribLocation(yuvProgram, "aTexCoord")
        positions.position(0)
        textureCoordinates.position(0)
        GLES30.glEnableVertexAttribArray(positionLocation)
        GLES30.glEnableVertexAttribArray(textureLocation)
        GLES30.glVertexAttribPointer(positionLocation, 2, GLES30.GL_FLOAT, false, 0, positions)
        GLES30.glVertexAttribPointer(textureLocation, 2, GLES30.GL_FLOAT, false, 0, textureCoordinates)
        val uniforms = arrayOf("uY" to yTexture, "uU" to uTexture, "uV" to vTexture)
        uniforms.forEachIndexed { index, pair ->
            GLES30.glActiveTexture(GLES30.GL_TEXTURE0 + index)
            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, pair.second)
            GLES30.glUniform1i(GLES30.glGetUniformLocation(yuvProgram, pair.first), index)
        }
        val look = settings.get()
        fun scalar(name: String, default: Double) = (look[name] ?: default).toFloat()
        GLES30.glUniform1f(GLES30.glGetUniformLocation(yuvProgram, "uSaturation"), scalar("saturation", 1.0))
        GLES30.glUniform1f(GLES30.glGetUniformLocation(yuvProgram, "uContrast"), scalar("contrast", 1.0))
        GLES30.glUniform1f(GLES30.glGetUniformLocation(yuvProgram, "uWarmth"), scalar("warmth", 0.0) * 0.22f)
        GLES30.glUniform1f(GLES30.glGetUniformLocation(yuvProgram, "uBrightness"), scalar("brightness", 0.0) * 0.30f)
        GLES30.glUniform1f(GLES30.glGetUniformLocation(yuvProgram, "uTint"), scalar("tint", 0.0))
        GLES30.glUniform1f(GLES30.glGetUniformLocation(yuvProgram, "uFade"), scalar("fade", 0.0))
        GLES30.glDrawArrays(GLES30.GL_TRIANGLE_STRIP, 0, 4)
        GLES30.glDisableVertexAttribArray(positionLocation)
        GLES30.glDisableVertexAttribArray(textureLocation)
        GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, 0)
        check(GLES30.glGetError() == GLES30.GL_NO_ERROR) { "YUV camera frame upload failed in OpenGL." }
    }

    private fun readTextureToI420(textureId: Int, width: Int, height: Int): JavaI420Buffer {
        GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, frameBuffer)
        GLES30.glFramebufferTexture2D(
            GLES30.GL_FRAMEBUFFER, GLES30.GL_COLOR_ATTACHMENT0,
            GLES30.GL_TEXTURE_2D, textureId, 0,
        )
        check(GLES30.glCheckFramebufferStatus(GLES30.GL_FRAMEBUFFER) == GLES30.GL_FRAMEBUFFER_COMPLETE) {
            "Tencent output texture is not readable in the active EGL context."
        }
        GLES30.glPixelStorei(GLES30.GL_PACK_ALIGNMENT, 1)
        rgbaReadback.clear()
        GLES30.glReadPixels(0, 0, width, height, GLES30.GL_RGBA, GLES30.GL_UNSIGNED_BYTE, rgbaReadback)
        GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, 0)
        check(GLES30.glGetError() == GLES30.GL_NO_ERROR) { "Tencent output texture readback failed." }

        val output = JavaI420Buffer.allocate(width, height)
        val outY = output.dataY
        val outU = output.dataU
        val outV = output.dataV
        for (row in 0 until height) {
            for (column in 0 until width) {
                val index = (row * width + column) * 4
                val red = rgbaReadback.get(index).toInt() and 255
                val green = rgbaReadback.get(index + 1).toInt() and 255
                val blue = rgbaReadback.get(index + 2).toInt() and 255
                val yy = ((66 * red + 129 * green + 25 * blue + 128) shr 8) + 16
                outY.put(row * output.strideY + column, yy.coerceIn(0, 255).toByte())
            }
        }
        val cw = (width + 1) / 2
        val ch = (height + 1) / 2
        for (row in 0 until ch) {
            for (column in 0 until cw) {
                var sumU = 0
                var sumV = 0
                var count = 0
                for (dy in 0..1) for (dx in 0..1) {
                    val x = column * 2 + dx
                    val y = row * 2 + dy
                    if (x >= width || y >= height) continue
                    val index = (y * width + x) * 4
                    val red = rgbaReadback.get(index).toInt() and 255
                    val green = rgbaReadback.get(index + 1).toInt() and 255
                    val blue = rgbaReadback.get(index + 2).toInt() and 255
                    sumU += ((-38 * red - 74 * green + 112 * blue + 128) shr 8) + 128
                    sumV += ((112 * red - 94 * green - 18 * blue + 128) shr 8) + 128
                    count++
                }
                outU.put(row * output.strideU + column, (sumU / count).coerceIn(0, 255).toByte())
                outV.put(row * output.strideV + column, (sumV / count).coerceIn(0, 255).toByte())
            }
        }
        return output
    }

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
        // WebRTC rotation is clockwise; Tencent's orientation API expects
        // the counter-clockwise correction required to make the face upright.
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
    fun updateSettings(next: Map<String, Double>, nextFilterId: String) {
        runOnWorker(5_000) {
            val filterChanged = filterId.get() != nextFilterId
            settings.set(next.toMap())
            filterId.set(nextFilterId)
            applySettings(settings.get(), filterId.get())
            if (filterChanged) firstFrame = true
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
            val materialKey = resolvedPath ?: materialHint
            if (effectValue <= 0) {
                activeEffectResources.remove(effectName)
            } else if (!materialKey.isNullOrBlank()) {
                val previousKey = activeEffectResources[effectName]
                if (previousKey != materialKey) firstFrame = true
                activeEffectResources[effectName] = materialKey
            }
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
        val root = File(context.filesDir, "xmagic/light_material/lut")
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
        // Xmagic S1-07 face-shape and teeth effects use these documented
        // effect identifiers; these controls were previously never sent.
        engine.setEffect("basicV7.natureFace", level("faceSlim"), null, null)
        engine.setEffect("beauty.toothWhiten", level("teethWhitening"), null, null)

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
        val root = File(context.filesDir, "xmagic/light_material/lut")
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
                if (eglDisplay != EGL14.EGL_NO_DISPLAY) {
                    if (yuvProgram != 0) GLES30.glDeleteProgram(yuvProgram)
                    val textures = intArrayOf(yTexture, uTexture, vTexture, inputTexture).filter { it != 0 }.toIntArray()
                    if (textures.isNotEmpty()) GLES30.glDeleteTextures(textures.size, textures, 0)
                    if (frameBuffer != 0) GLES30.glDeleteFramebuffers(1, intArrayOf(frameBuffer), 0)
                    GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, 0)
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
