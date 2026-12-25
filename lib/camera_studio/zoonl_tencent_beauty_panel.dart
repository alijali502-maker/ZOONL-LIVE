import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:tencent_effect_flutter/uikit/callback/te_default_panel_view_callback.dart';
import 'package:tencent_effect_flutter/uikit/config/te_effect_plan.dart';
import 'package:tencent_effect_flutter/uikit/config/te_res_config.dart';
import 'package:tencent_effect_flutter/uikit/model/te_ui_property.dart';
import 'package:tencent_effect_flutter/uikit/producer/te_general_data_producer.dart';
import 'package:tencent_effect_flutter/uikit/utils/te_producer_utils.dart';
import 'package:tencent_effect_flutter/uikit/view/te_beauty_panel_view.dart';

import 'zoonl_beauty_track_processor.dart';

/// Tencent's official S1-07 panel, routed to ZOONL's existing LiveKit Xmagic instance.
class ZoonlTencentBeautyPanel extends StatefulWidget {
  const ZoonlTencentBeautyPanel({super.key, required this.processor});
  final ZoonlBeautyTrackProcessor processor;

  @override
  State<ZoonlTencentBeautyPanel> createState() => _ZoonlTencentBeautyPanelState();
}

class _ZoonlTencentBeautyPanelState extends State<ZoonlTencentBeautyPanel> {
  late final TEGeneralDataProducer _producer;
  late final _ZoonlTencentPanelCallback _callback;
  static List<TESDKParam> _savedParams = <TESDKParam>[];

  @override
  void initState() {
    super.initState();
    final config = TEResConfig.getConfig();
    config.panelBackgroundColor = const Color(0xFF3A2850);
    config.setPanelViewResAndEffectPlanName('assets/beauty_panel/index.json', EffectPlan.S1_07);
    config.setDisPlayNameKey('en');
    _producer = TEGeneralDataProducer()..setPanelDataList(config.defaultPanelDataList);
    _callback = _ZoonlTencentPanelCallback(widget.processor);
    _producer.setUsedParams(_savedParams);
  }

  @override
  void dispose() {
    _savedParams = _callback.getUsedParams();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      TEBeautyPanelView(_callback, _producer, _callback.panelController);
}

class _ZoonlTencentPanelCallback extends TEDefaultPanelViewCallBack {
  _ZoonlTencentPanelCallback(this.processor);
  final ZoonlBeautyTrackProcessor processor;
  Future<void> _pending = Future<void>.value();

  void _enqueue(TESDKParam param) {
    _pending = _pending.then((_) => _apply(param)).catchError((Object error, StackTrace stack) {
      debugPrint('ZOONL Tencent panel effect failed: $error');
    });
  }

  Future<void> _apply(TESDKParam param) async {
    if (param.effectName == null || param.effectName!.isEmpty) return;
    final resolved = param.clone();
    await TEProducerUtils.completionResPathForTESDKParam(resolved);
    await processor.applyTencentEffect(
      effectName: resolved.effectName!,
      effectValue: resolved.effectValue,
      resourcePath: resolved.resourcePath,
      extraInfo: resolved.extraInfo,
    );
  }

  @override
  void onUpdateEffect(TESDKParam sdkParam) {
    if (sdkParam.effectName == null) return;
    paramManager.putTEParam(sdkParam);
    if (sdkParam.effectName == TESDKParam.BEAUTY_TEMPLATE_EFFECT_NAME && sdkParam.tag is List) {
      for (final item in sdkParam.tag as List<TESDKParam>) {
        _enqueue(item);
      }
      return;
    }
    _enqueue(sdkParam);
  }

  @override
  void onUpdateEffectList(List<TESDKParam> sdkParams) {
    for (final param in sdkParams) {
      onUpdateEffect(param);
    }
  }

  @override
  void onDefaultEffectList(List<TESDKParam> paramList) => onUpdateEffectList(paramList);

  @override
  void onClickCustomSeg(TEUIProperty uiProperty) async {
    final param = uiProperty.sdkParam;
    if (param == null) return;
    final file = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 100);
    if (file == null) return;
    param.extraInfo ??= <String, String>{};
    param.extraInfo![TESDKParam.EXTRA_INFO_KEY_BG_TYPE] = TESDKParam.EXTRA_INFO_BG_TYPE_IMG;
    param.extraInfo![TESDKParam.EXTRA_INFO_KEY_BG_PATH] = file.path;
    onUpdateEffect(param);
    panelController.checkPanelViewItem(uiProperty);
  }

  @override
  void onRevertBtnClick(BuildContext context, TEBeautyPanelView panelView) {
    revertEffectAndPanelView(context);
  }

  @override
  void onCompareBtnPressed(bool pressed) {
    // Avoid pausing a separate Tencent singleton; the LiveKit processor owns rendering.
  }
}
