import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'kitchen_equipment.dart';
import 'kitchen_scene.dart';

/// 离线 GPU WebGL PBR Three.js 3D 厨房渲染器（仅在真机 Android/iOS 启用，测试环境自动回退矢量画布）。
class KitchenSceneWebGL extends StatefulWidget {
  const KitchenSceneWebGL({
    super.key,
    required this.stations,
    required this.equipment,
    required this.skin,
    required this.lighting,
    required this.selectedStationId,
    required this.onSelectStation,
    this.immersive = false,
    this.cameraCommand,
  });

  final List<KitchenStation> stations;
  final KitchenEquipment equipment;
  final KitchenSkin skin;
  final KitchenLighting lighting;
  final String? selectedStationId;
  final ValueChanged<String> onSelectStation;
  final bool immersive;
  final ValueNotifier<({int seq, String action})>? cameraCommand;

  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS) &&
      WebViewPlatform.instance != null;

  @override
  State<KitchenSceneWebGL> createState() => _KitchenSceneWebGLState();
}

class _KitchenSceneWebGLState extends State<KitchenSceneWebGL> {
  late final WebViewController _controller;
  bool _ready = false;
  String? _lastPayload;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.transparent)
      ..addJavaScriptChannel(
        'WechefBridge',
        onMessageReceived: (message) {
          try {
            final data = jsonDecode(message.message) as Map;
            if (data['type'] == 'select' && data['id'] is String) {
              widget.onSelectStation(data['id'] as String);
            }
          } catch (_) {}
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            _ready = true;
            _pushState();
          },
        ),
      )
      ..loadFlutterAsset('assets/kitchen_3d/index.html');
    widget.cameraCommand?.addListener(_onCameraCommand);
  }

  @override
  void didUpdateWidget(covariant KitchenSceneWebGL oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cameraCommand != widget.cameraCommand) {
      oldWidget.cameraCommand?.removeListener(_onCameraCommand);
      widget.cameraCommand?.addListener(_onCameraCommand);
    }
    if (_ready) _pushState();
  }

  @override
  void dispose() {
    widget.cameraCommand?.removeListener(_onCameraCommand);
    super.dispose();
  }

  void _onCameraCommand() {
    final cmd = widget.cameraCommand?.value;
    if (!_ready || cmd == null || cmd.action.isEmpty) return;
    _controller.runJavaScript(
      'window.wechefCameraAction && window.wechefCameraAction(${jsonEncode(cmd.action)});',
    );
  }

  void _pushState() {
    final payload = jsonEncode({
      'burners': widget.equipment.burners,
      'skin': widget.skin.name,
      'lighting': widget.lighting.name,
      'stove': widget.equipment.stove.name,
      'tableware': widget.equipment.tableware.name,
      'immersive': widget.immersive,
      'selected': widget.selectedStationId,
      'stations': [
        for (final s in widget.stations)
          {
            'id': s.id,
            'kind': s.kind,
            'use': s.use.name,
            'label': s.displayName,
            if (s.burnerId != null) 'burnerId': s.burnerId,
          },
      ],
    });
    if (_lastPayload == payload) return;
    _lastPayload = payload;
    _controller.runJavaScript(
      'window.wechefSetState && window.wechefSetState(${jsonEncode(payload)});',
    );
  }

  @override
  Widget build(BuildContext context) => WebViewWidget(
    controller: _controller,
    gestureRecognizers: {
      Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer()),
    },
  );
}
