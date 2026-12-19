#!/usr/bin/env python3
"""Patch native_video_editor's Android exporter with ZOONL's color shader."""
import json
from pathlib import Path
from urllib.parse import unquote, urlparse

config = Path(".dart_tool/package_config.json")
if not config.is_file():
    raise SystemExit("Flutter package configuration is missing.")
packages = json.loads(config.read_text())["packages"]
entry = next((item for item in packages if item["name"] == "native_video_editor"), None)
if entry is None:
    raise SystemExit("native_video_editor is not installed.")
uri = urlparse(entry["rootUri"])
root = Path(unquote(uri.path)) if uri.scheme == "file" else (config.parent / unquote(entry["rootUri"])).resolve()
dart_request = root / "lib/src/models/video_edit_request.dart"
if not dart_request.is_file():
    raise SystemExit("The expected native_video_editor Dart request model was not found.")
dart_source = dart_request.read_text()
if "final Map<String, double> zoonlBeauty;" not in dart_source:
    dart_source = dart_source.replace(
        "    this.muteAudio = false,",
        "    this.muteAudio = false,\n    this.zoonlBeauty = const <String, double>{},",
        1,
    )
    dart_source = dart_source.replace(
        "  final bool muteAudio;",
        "  final bool muteAudio;\n\n  /// Optional ZOONL native color controls for Android video export.\n  final Map<String, double> zoonlBeauty;",
        1,
    )
    dart_source = dart_source.replace(
        "      'muteAudio': muteAudio,",
        "      'muteAudio': muteAudio,\n      'zoonlBeauty': zoonlBeauty,",
        1,
    )
    dart_source = dart_source.replace(
        "    cropRect?.validate();",
        """    const allowedBeautyKeys = <String>{
      'saturation', 'contrast', 'warmth', 'brightness', 'tint', 'whitening',
    };
    if (!zoonlBeauty.keys.every(allowedBeautyKeys.contains) ||
        zoonlBeauty.values.any((value) => !value.isFinite)) {
      throw ArgumentError('zoonlBeauty contains invalid native color controls.');
    }
    cropRect?.validate();""",
        1,
    )
    dart_request.write_text(dart_source)

request = root / "android/src/main/kotlin/com/example/native_video_editor/VideoEditRequest.kt"
pipeline = root / "android/src/main/kotlin/com/example/native_video_editor/VideoTransformerPipeline.kt"
if not request.is_file() or not pipeline.is_file():
    raise SystemExit("Expected native_video_editor Android sources were not found.")

source = request.read_text()
if "val zoonlBeauty: Map<String, Float>" not in source:
    source = source.replace(
        "    val muteAudio: Boolean,",
        "    val muteAudio: Boolean,\n    val zoonlBeauty: Map<String, Float>,",
        1,
    )
    marker = '            val cropMap = map["cropRect"] as? Map<*, *>'
    parse = marker + """
            val zoonlBeauty = (map["zoonlBeauty"] as? Map<*, *>)
                ?.mapNotNull { (key, value) ->
                    val name = key as? String
                    val number = value as? Number
                    if (name != null && number != null && number.toFloat().isFinite()) {
                        name to number.toFloat()
                    } else null
                }?.toMap() ?: emptyMap()
            require(zoonlBeauty.keys.all {
                it in setOf("saturation", "contrast", "warmth", "brightness", "tint", "whitening")
            }) { "zoonlBeauty contains an unsupported control." }
"""
    if marker not in source:
        raise SystemExit("VideoEditRequest parser changed; refusing unsafe patch.")
    source = source.replace(marker, parse, 1)
    source = source.replace(
        '                muteAudio = map["muteAudio"] as? Boolean ?: false,',
        "                muteAudio = map[\"muteAudio\"] as? Boolean ?: false,\n                zoonlBeauty = zoonlBeauty,",
        1,
    )
    request.write_text(source)

source = pipeline.read_text()
if "private class ZoonlBeautyRgbEffect" not in source:
    import_marker = "import androidx.media3.effect.Presentation"
    if import_marker not in source:
        raise SystemExit("Media3 Presentation import changed; refusing unsafe patch.")
    source = source.replace(import_marker, import_marker + "\nimport androidx.media3.effect.RgbMatrix", 1)
    effect_marker = "    private fun buildVideoEffects(request: VideoEditRequest): List<Effect> {\n        val effects = mutableListOf<Effect>()"
    effect_insert = effect_marker + """
        if (request.zoonlBeauty.isNotEmpty()) {
            effects += ZoonlBeautyRgbEffect(request.zoonlBeauty)
        }"""
    if effect_marker not in source:
        raise SystemExit("Video effect builder changed; refusing unsafe patch.")
    source = source.replace(effect_marker, effect_insert, 1)
    source += """

@UnstableApi
private class ZoonlBeautyRgbEffect(
    private val controls: Map<String, Float>,
) : RgbMatrix {
    override fun getMatrix(presentationTimeUs: Long, useHdr: Boolean): FloatArray {
        val saturation = (controls["saturation"] ?: 1f).coerceIn(0f, 2f)
        val contrast = (controls["contrast"] ?: 1f).coerceIn(0f, 2f)
        val warmth = (controls["warmth"] ?: 0f).coerceIn(-1f, 1f)
        val brightness = (controls["brightness"] ?: 0f).coerceIn(-0.5f, 0.5f)
        val tint = (controls["tint"] ?: 0f).coerceIn(-1f, 1f)
        val whitening = (controls["whitening"] ?: 0f).coerceIn(0f, 1f) * 0.12f
        val redGain = 1f + warmth * 0.16f + tint * 0.045f
        val greenGain = 1f + warmth * 0.025f
        val blueGain = 1f - warmth * 0.16f - tint * 0.045f
        val lr = 0.2126f
        val lg = 0.7152f
        val lb = 0.0722f
        val inverse = 1f - saturation
        val offset = brightness + whitening
        // AndroidX Media3 RgbMatrix uses an OpenGL column-major matrix.
        return floatArrayOf(
            (lr * inverse + saturation) * contrast * redGain,
            (lr * inverse) * contrast * greenGain,
            (lr * inverse) * contrast * blueGain,
            0f,
            (lg * inverse) * contrast * redGain,
            (lg * inverse + saturation) * contrast * greenGain,
            (lg * inverse) * contrast * blueGain,
            0f,
            (lb * inverse) * contrast * redGain,
            (lb * inverse) * contrast * greenGain,
            (lb * inverse + saturation) * contrast * blueGain,
            0f,
            offset, offset, offset, 1f,
        )
    }
}
"""
    pipeline.write_text(source)

print("ZOONL native Short-video color export shader is installed.")
