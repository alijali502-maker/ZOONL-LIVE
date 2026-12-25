package com.zoonllive.zoonl_live

import com.cloudwebrtc.webrtc.FlutterWebRTCPlugin
import com.cloudwebrtc.webrtc.video.LocalVideoTrack
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ConcurrentHashMap

class MainActivity : FlutterActivity() {
    private data class AttachedProcessor(
        val track: LocalVideoTrack,
        val processor: TencentBeautyFrameProcessor,
    )

    private val processors = ConcurrentHashMap<String, AttachedProcessor>()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "zoonl_beauty_native",
        ).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "attach" -> {
                        val trackId = call.argument<String>("trackId")
                            ?: throw IllegalArgumentException("trackId is required.")
                        val config = call.argument<Map<String, Double>>("settings") ?: emptyMap()
                        val filterId = call.argument<String>("filterId") ?: ""
                        processors.remove(trackId)?.let { previous ->
                            previous.track.removeProcessor(previous.processor)
                            previous.processor.close()
                        }
                        val plugin = FlutterWebRTCPlugin.sharedSingleton
                            ?: throw IllegalStateException("flutter_webrtc is not initialized.")
                        val track = plugin.getLocalTrack(trackId) as? LocalVideoTrack
                            ?: throw IllegalStateException("The local camera track was not found: $trackId")
                        // License verification and Xmagic/EGL initialization run off the UI thread.
                        Thread({
                            var processor: TencentBeautyFrameProcessor? = null
                            try {
                                val readyProcessor = TencentBeautyFrameProcessor.create(applicationContext, config, filterId)
                                processor = readyProcessor
                                runOnUiThread {
                                    try {
                                        track.addProcessor(readyProcessor)
                                        processors[trackId] = AttachedProcessor(track, readyProcessor)
                                        result.success(true)
                                    } catch (error: Throwable) {
                                        readyProcessor.close()
                                        result.error("ZOONL_TENCENT_BEAUTY", error.message, null)
                                    }
                                }
                            } catch (error: Throwable) {
                                processor?.close()
                                val details = generateSequence(error) { it.cause }
                                    .take(8)
                                    .map { cause -> "${cause.javaClass.name}: ${cause.message ?: "(no message)"}" }
                                    .joinToString(" <- ")
                                android.util.Log.e("ZOONL_TENCENT_BEAUTY", "Tencent camera initialization failed: $details", error)
                                runOnUiThread { result.error("ZOONL_TENCENT_BEAUTY", details, null) }
                            }
                        }, "zoonl-tencent-license-init").start()
                    }

                    "update" -> {
                        val trackId = call.argument<String>("trackId")
                            ?: throw IllegalArgumentException("trackId is required.")
                        val config = call.argument<Map<String, Double>>("settings") ?: emptyMap()
                        val filterId = call.argument<String>("filterId") ?: ""
                        val attached = processors[trackId]
                            ?: throw IllegalStateException("Tencent Xmagic processor is not attached to $trackId")
                        attached.processor.updateSettings(config, filterId)
                        result.success(true)
                    }

                    "effect" -> {
                        val trackId = call.argument<String>("trackId")
                            ?: throw IllegalArgumentException("trackId is required.")
                        val effectName = call.argument<String>("effectName")
                            ?: throw IllegalArgumentException("effectName is required.")
                        val effectValue = call.argument<Int>("effectValue") ?: 0
                        val materialHint = call.argument<String>("materialHint")
                        val resourcePath = call.argument<String>("resourcePath")
                        val extraInfo = call.argument<Map<String, String>>("extraInfo")
                        val attached = processors[trackId]
                            ?: throw IllegalStateException("Tencent Xmagic processor is not attached to $trackId")
                        attached.processor.applyEffect(effectName, effectValue, resourcePath, extraInfo, materialHint)
                        result.success(true)
                    }

                    "filters" -> {
                        val trackId = call.argument<String>("trackId")
                            ?: throw IllegalArgumentException("trackId is required.")
                        val attached = processors[trackId]
                            ?: throw IllegalStateException("Tencent Xmagic processor is not attached to $trackId")
                        result.success(attached.processor.availableFilters())
                    }

                    "keepScreenOn" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        runOnUiThread {
                            if (enabled) {
                                window.addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            } else {
                                window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            }
                        }
                        result.success(true)
                    }

                    "detach" -> {
                        val trackId = call.argument<String>("trackId")
                            ?: throw IllegalArgumentException("trackId is required.")
                        processors.remove(trackId)?.let { attached ->
                            attached.track.removeProcessor(attached.processor)
                            attached.processor.close()
                        }
                        result.success(true)
                    }

                    else -> result.notImplemented()
                }
            } catch (error: Throwable) {
                val details = generateSequence(error) { it.cause }
                    .take(8)
                    .map { cause ->
                        "${cause.javaClass.name}: ${cause.message ?: "(no message)"}"
                    }
                    .joinToString(" <- ")
                android.util.Log.e("ZOONL_TENCENT_BEAUTY", "Tencent beauty operation ${call.method} failed: $details", error)
                result.error("ZOONL_BEAUTY", details, null)
            }
        }
    }

    override fun onResume() {
        super.onResume()
        processors.values.forEach { attached -> attached.processor.onHostResume() }
    }

    override fun onPause() {
        processors.values.forEach { attached -> attached.processor.onHostPause() }
        super.onPause()
    }

    override fun onDestroy() {
        window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        processors.values.forEach { attached ->
            try {
                attached.track.removeProcessor(attached.processor)
                attached.processor.close()
            } catch (_: Throwable) {
            }
        }
        processors.clear()
        super.onDestroy()
    }
}
