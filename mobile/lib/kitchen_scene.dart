import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

import 'kitchen_equipment.dart';
import 'kitchen_scene_webgl.dart';
import 'cooking_step_list.dart';
import 'wechef_atmosphere.dart' show wechefMood;
import 'wechef_theme.dart';

const preparationStation = '备菜台';
const platingStation = '出餐台';

enum KitchenLighting {
  morning('清晨'),
  dusk('傍晚'),
  night('夜间');

  const KitchenLighting(this.label);
  final String label;
}

enum StationUse {
  idle('空闲', Color(0xFF536259)),
  ready('可开始', Color(0xFF35584A)),
  waiting('等待', Color(0xFF6B756E)),
  running('使用中', Color(0xFF2F6B54)),
  paused('暂停占用', Color(0xFF8A6126)),
  expired('到点待确认', Color(0xFFC2552D)),
  queuedCheck('待检查', Color(0xFFB86A28)),
  held('同一步骤占用', Color(0xFF536259)),
  complete('刚完成', Color(0xFF35584A));

  const StationUse(this.label, this.color);
  final String label;
  final Color color;
}

class KitchenStation {
  const KitchenStation(
    this.id,
    this.kind,
    this.use, {
    this.label,
    this.burnerId,
  });
  final String id;
  final String kind;
  final StationUse use;
  final String? label;
  final String? burnerId;

  String get displayName => label ?? id;
}

class KitchenScene extends StatefulWidget {
  const KitchenScene({
    super.key,
    required this.stations,
    required this.equipment,
    this.stationDetails,
    this.immersive = false,
    this.progress,
    this.mealTools,
    this.stepGuide = const [],
    this.currentStepLabel = '现在做',
    this.stepLabels = const {},
    this.focusedDetails,
    this.onSkinChanged,
  });

  final List<KitchenStation> stations;
  final KitchenEquipment equipment;
  final Widget Function(KitchenStation station)? stationDetails;
  final bool immersive;
  final String? progress;
  final Widget? mealTools;
  final List<CookingStepSummary> stepGuide;
  final String currentStepLabel;
  final Map<String, String> stepLabels;
  final Widget? Function(String taskId)? focusedDetails;
  final ValueChanged<KitchenSkin>? onSkinChanged;

  @override
  State<KitchenScene> createState() => _KitchenSceneState();
}

class _KitchenSceneState extends State<KitchenScene> {
  String? _selection;
  String? _focusedTask;
  late double _yaw = _defaultYaw;
  late double _pitch = _defaultPitch;
  late double _zoom = _defaultZoom;
  double _gestureZoom = 1;
  bool _showSteps = false;
  bool _hideGuideTray = false;
  bool _closeUp = false;
  double? _savedYaw;
  double? _savedPitch;
  double? _savedZoom;
  KitchenLighting _lighting = KitchenLighting.morning;
  bool _userChoseLighting = false;
  late KitchenSkin _skin = widget.equipment.skin;
  _RoomDefinition? _room;
  _KitchenModel? _geometry;
  String? _geometryKey;
  final _stepScroll = ScrollController();
  final _camCmd = ValueNotifier<({int seq, String action})>((
    seq: 0,
    action: '',
  ));
  int _camSeq = 0;

  void _sendCamera(String action) {
    _camCmd.value = (seq: ++_camSeq, action: action);
  }
  double get _defaultYaw => widget.immersive ? -.18 : -.26;
  double get _defaultPitch => widget.immersive ? .46 : .44;
  double get _defaultZoom => widget.immersive ? .92 : .92;

  @override
  void initState() {
    super.initState();
    _RoomDefinition.load.then((room) {
      if (mounted && room != null) {
        setState(() {
          _room = room;
          _geometry = null;
        });
      }
    });
  }

  @override
  void dispose() {
    _stepScroll.dispose();
    _camCmd.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant KitchenScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.equipment.skin != widget.equipment.skin) {
      _skin = widget.equipment.skin;
    }
    if (_selection != null &&
        !widget.stations.any((station) => station.id == _selection)) {
      _selection = null;
      _focusedTask = null;
    }
    if (_focusedTask != null &&
        !widget.stepGuide.any((step) => step.id == _focusedTask)) {
      _focusedTask = null;
      _selection = null;
      _showSteps = false;
    }
  }

  void _select(String? station, {String? taskId}) {
    if (_stepScroll.hasClients) _stepScroll.jumpTo(0);
    setState(() {
      _selection = station;
      _focusedTask = taskId;
      _hideGuideTray = false;
      _showSteps = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = WcPalette.of(context);
    final effectiveLighting =
        (!_userChoseLighting && p.isDark && _lighting == KitchenLighting.morning)
        ? KitchenLighting.night
        : _lighting;
    final selected = widget.stations
        .where((station) => station.id == _selection)
        .firstOrNull;
    final geometryKey = [
      widget.equipment.burners,
      widget.equipment.stove.name,
      widget.equipment.tableware.name,
      _skin.name,
      for (final station in widget.stations)
        '${station.id}:${station.kind}:${station.label ?? ''}:${station.burnerId ?? ''}',
    ].join('/');
    if (_geometry == null || _geometryKey != geometryKey) {
      _geometry = _KitchenModel(widget.stations, widget.equipment, _room, _skin);
      _geometryKey = geometryKey;
    }
    final painter = _KitchenPainter(
      widget.stations,
      _geometry!,
      selected?.id,
      _yaw,
      _pitch,
      _zoom,
      widget.immersive,
      effectiveLighting,
      _skin,
    );
    if (widget.immersive) {
      return _immersive(painter, selected, context, effectiveLighting);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: p.isDark ? p.glassEdge : p.line,
              width: 1.0,
            ),
            boxShadow: p.isDark
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.36),
                      blurRadius: 22,
                      offset: const Offset(0, 10),
                    ),
                  ]
                : Wc.cardShadow,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(23),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final size = Size(
                  constraints.maxWidth,
                  (constraints.maxWidth * .92).clamp(280, 440),
                );
                return Stack(
                  children: [
                    _surface(painter, size, effectiveLighting),
                    Positioned(
                      top: 12,
                      left: 12,
                      right: 12,
                      child: _spatialPills(context, effectiveLighting),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 10),
        _cameraControls(context),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final station in widget.stations)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: _stationChip(station, selected?.id),
                ),
            ],
          ),
        ),
        if (selected != null && widget.stationDetails != null)
          KeyedSubtree(
            key: const Key('kitchen-3d-step'),
            child: widget.stationDetails!(selected),
          ),
      ],
    );
  }

  void _toggleCloseUp() {
    setState(() {
      if (_closeUp) {
        _yaw = _savedYaw ?? _defaultYaw;
        _pitch = _savedPitch ?? _defaultPitch;
        _zoom = _savedZoom ?? _defaultZoom;
        _closeUp = false;
      } else {
        _savedYaw = _yaw;
        _savedPitch = _pitch;
        _savedZoom = _zoom;
        _zoom = 1.34;
        _pitch = .44;
        _closeUp = true;
      }
    });
    _sendCamera(_closeUp ? 'closeup' : 'reset');
  }

  void _cycleLighting(KitchenLighting current) {
    setState(() {
      _userChoseLighting = true;
      const modes = KitchenLighting.values;
      _lighting = modes[(modes.indexOf(current) + 1) % modes.length];
    });
  }

  void _cycleSkin() {
    const skins = KitchenSkin.values;
    final next = skins[(skins.indexOf(_skin) + 1) % skins.length];
    setState(() {
      _userChoseLighting = true;
      _skin = next;
      if (next == KitchenSkin.walnutNight && _lighting == KitchenLighting.morning) {
        _lighting = KitchenLighting.night;
      } else if (next != KitchenSkin.walnutNight && _lighting == KitchenLighting.night) {
        _lighting = KitchenLighting.morning;
      }
    });
    widget.onSkinChanged?.call(next);
  }

  Widget _cameraControls(BuildContext context) {
    final p = WcPalette.of(context);
    final style = OutlinedButton.styleFrom(
      backgroundColor: Colors.transparent,
      foregroundColor: p.ink,
      side: BorderSide.none,
      minimumSize: const Size(0, 34),
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      textStyle: const TextStyle(
        fontFamily: Wc.fontSans,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
      shape: const StadiumBorder(),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    Widget action(String label, VoidCallback onTap) => OutlinedButton(
      style: style,
      onPressed: onTap,
      child: Text(label),
    );
    Widget divider() => Container(width: 1, height: 14, color: p.line);
    return Container(
      key: const ValueKey('kitchen-camera-controls'),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: p.line),
        boxShadow: p.isDark ? null : Wc.cardShadow,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                action('向左转', () {
                  setState(() {
                    _closeUp = false;
                    _yaw = (_yaw - .18).clamp(-.76, .76);
                  });
                  _sendCamera('left');
                }),
                divider(),
                action('向右转', () {
                  setState(() {
                    _closeUp = false;
                    _yaw = (_yaw + .18).clamp(-.76, .76);
                  });
                  _sendCamera('right');
                }),
                divider(),
                action('放大', () {
                  setState(() {
                    _closeUp = false;
                    _zoom = (_zoom * 1.13).clamp(.70, 1.50);
                  });
                  _sendCamera('zoomIn');
                }),
                divider(),
                action('缩小', () {
                  setState(() {
                    _closeUp = false;
                    _zoom = (_zoom / 1.13).clamp(.70, 1.50);
                  });
                  _sendCamera('zoomOut');
                }),
                divider(),
                action('重置视角', () {
                  setState(() {
                    _closeUp = false;
                    _yaw = _defaultYaw;
                    _pitch = _defaultPitch;
                    _zoom = _defaultZoom;
                  });
                  _sendCamera('reset');
                }),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _spatialPills(BuildContext context, KitchenLighting effectiveLighting) {
    final p = WcPalette.of(context);
    final darkPills =
        p.isDark ||
        _skin == KitchenSkin.walnutNight ||
        effectiveLighting == KitchenLighting.night;
    Widget pill({
      Key? key,
      required VoidCallback onTap,
      required Widget child,
      bool active = false,
    }) => Material(
      key: key,
      color: active
          ? p.heroBg
          : darkPills
          ? const Color(0xD9191716)
          : const Color(0xEBFFFFFF),
      shape: StadiumBorder(
        side: BorderSide(
          color: active
              ? p.heroAccent.withValues(alpha: 0.72)
              : darkPills
              ? p.heroEdge
              : const Color(0x18141210),
        ),
      ),
      elevation: 2,
      shadowColor: const Color(0xFF141210).withValues(alpha: 0.16),
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          child: DefaultTextStyle(
            style: TextStyle(
              fontFamily: Wc.fontSans,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: active || darkPills ? p.heroInk : Wc.ink,
            ),
            child: child,
          ),
        ),
      ),
    );
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      runSpacing: 6,
      children: [
        pill(
          key: const ValueKey('kitchen-skin-toggle'),
          onTap: _cycleSkin,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 9,
                height: 9,
                margin: const EdgeInsets.only(right: 5),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _skin.primarySwatch,
                  border: Border.all(color: _skin.secondarySwatch, width: 1.4),
                ),
              ),
              Text(_skin.label),
            ],
          ),
        ),
        pill(
          onTap: () => _cycleLighting(effectiveLighting),
          child: Text('${effectiveLighting.label}光'),
        ),
        pill(
          onTap: _toggleCloseUp,
          active: _closeUp,
          child: Text(_closeUp ? '返回全景' : '全景'),
        ),
      ],
    );
  }

  Widget _surface(
    _KitchenPainter painter,
    Size size,
    KitchenLighting effectiveLighting,
  ) {
    if (KitchenSceneWebGL.supported) {
      return SizedBox(
        key: const Key('kitchen-3d-canvas'),
        width: size.width,
        height: size.height,
        child: KitchenSceneWebGL(
          stations: widget.stations,
          equipment: widget.equipment,
          skin: _skin,
          lighting: effectiveLighting,
          selectedStationId: _selection,
          onSelectStation: (id) => _select(id),
          immersive: widget.immersive,
          cameraCommand: _camCmd,
        ),
      );
    }
    return Semantics(
      image: true,
      label: '有日照和木柜的厨房。拖动旋转，双指缩放，也可在下方选择工位。',
      child: GestureDetector(
        key: const Key('kitchen-3d-canvas'),
        behavior: HitTestBehavior.opaque,
        onTapUp: (details) {
          final station = painter.stationAt(details.localPosition, size);
          if (station != null) _select(station);
        },
        onScaleStart: (_) => _gestureZoom = _zoom,
        onScaleUpdate: (details) => setState(() {
          if (details.pointerCount > 1) {
            _zoom = (_gestureZoom * details.scale).clamp(.70, 1.50);
          } else {
            _yaw = (_yaw + details.focalPointDelta.dx * .008).clamp(-.76, .76);
            _pitch = (_pitch + details.focalPointDelta.dy * .006).clamp(
              .28,
              .90,
            );
          }
        }),
        child: RepaintBoundary(
          child: CustomPaint(size: size, painter: painter),
        ),
      ),
    );
  }

  Widget _stationChip(
    KitchenStation station,
    String? current, {
    bool translucent = false,
  }) {
    final p = WcPalette.of(context);
    return ChoiceChip(
      key: ValueKey('station-${station.id}'),
      backgroundColor: translucent
          ? (p.isDark ? const Color(0x4D1B1624) : const Color(0x66FFFFFF))
          : null,
      selectedColor: translucent
          ? p.accent.withValues(alpha: p.isDark ? 0.34 : 0.24)
          : null,
      side: translucent
          ? BorderSide(
              color: p.isDark
                  ? const Color(0x33FFE8D6)
                  : const Color(0x88FFFFFF),
              width: 0.8,
            )
          : null,
      label: Text(
        widget.stationDetails == null
            ? station.displayName
            : '${station.displayName} · ${station.use.label}',
      ),
      avatar: widget.stationDetails == null
          ? null
          : Icon(
              switch (station.use) {
                StationUse.expired => Icons.error,
                StationUse.complete => Icons.check_circle,
                _ => Icons.circle,
              },
              size: 12,
              color: station.use.color,
            ),
      selected: current == station.id,
      onSelected: (value) => _select(value ? station.id : null),
    );
  }

  Widget _immersive(
    _KitchenPainter painter,
    KitchenStation? selected,
    BuildContext sceneContext,
    KitchenLighting effectiveLighting,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ColoredBox(
        color: WcPalette.of(sceneContext).canvas,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: _cameraControls(sceneContext),
        ),
      ),
      Expanded(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.biggest;
            final focused = _focusedTask == null
                ? null
                : widget.focusedDetails?.call(_focusedTask!);
            return Stack(
              fit: StackFit.expand,
              children: [
                _surface(painter, size, effectiveLighting),
                Positioned(
                  top: 10,
                  left: 12,
                  right: 12,
                  child: _spatialPills(context, effectiveLighting),
                ),
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: Builder(
                    builder: (sheetCtx) {
                      final p = WcPalette.of(sheetCtx);
                      final sheetBody = Container(
                        decoration: BoxDecoration(
                          color: p.isDark
                              ? const Color(0x5E16121E)
                              : const Color(0x68FFFBF7),
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(26),
                          ),
                          border: Border(
                            top: BorderSide(
                              color: p.isDark
                                  ? const Color(0x36FFE8D6)
                                  : const Color(0xA6FFFFFF),
                              width: 1.0,
                            ),
                          ),
                        ),
                        child: Material(
                          type: MaterialType.transparency,
                          child: SafeArea(
                            top: false,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxHeight: size.height * .76,
                              ),
                              child: SingleChildScrollView(
                                primary: false,
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    12,
                                    6,
                                    12,
                                    6,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () => setState(() {
                                          _hideGuideTray = !_hideGuideTray;
                                          if (_hideGuideTray) {
                                            _showSteps = false;
                                          }
                                        }),
                                        child: Padding(
                                          padding: const EdgeInsets.only(
                                            bottom: 6,
                                          ),
                                          child: Row(
                                            children: [
                                              const Spacer(),
                                              Container(
                                                width: 36,
                                                height: 4,
                                                decoration: BoxDecoration(
                                                  color: p.inkSoft.withValues(
                                                    alpha: 0.42,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(2),
                                                ),
                                              ),
                                              Expanded(
                                                child: Align(
                                                  alignment:
                                                      Alignment.centerRight,
                                                  child: Text(
                                                    _hideGuideTray
                                                        ? '显示步骤'
                                                        : '隐藏步骤',
                                                    key: const ValueKey(
                                                      'kitchen-3d-toggle-panel',
                                                    ),
                                                    style: TextStyle(
                                                      fontFamily: Wc.fontSans,
                                                      fontSize: 11.5,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: p.accent,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      if (!_hideGuideTray) ...[
                                        for (final (index, step)
                                            in widget.stepGuide.take(3).indexed)
                                          CookingStepRow(
                                            key: ValueKey(
                                              'kitchen-guide-${step.id}',
                                            ),
                                            number: index + 1,
                                            label:
                                                widget.stepLabels[step.id] ??
                                                (index == 0
                                                    ? widget.currentStepLabel
                                                    : cookingStepLabels[index]),
                                            highlight:
                                                index == 0 ||
                                                widget.stepLabels[step.id]
                                                        ?.startsWith('现在做') ==
                                                    true,
                                            step: step,
                                            compact: true,
                                            translucent: true,
                                            onTap: () => _select(
                                              step.station,
                                              taskId: step.id,
                                            ),
                                          ),
                                      ],
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              widget.progress ?? '做饭工序',
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontFamily: Wc.fontSans,
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w600,
                                                color: p.ink,
                                              ),
                                            ),
                                          ),
                                          TextButton(
                                            style: TextButton.styleFrom(
                                              visualDensity:
                                                  VisualDensity.compact,
                                            ),
                                            onPressed: () => setState(() {
                                              _hideGuideTray = false;
                                              _showSteps = !_showSteps;
                                            }),
                                            child: Text(
                                              _showSteps ? '收起工序' : '展开工序',
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (!_hideGuideTray)
                                        SingleChildScrollView(
                                          scrollDirection: Axis.horizontal,
                                          child: Row(
                                            children: [
                                              for (final station
                                                  in widget.stations)
                                                Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                        right: 6,
                                                      ),
                                                  child: _stationChip(
                                                    station,
                                                    selected?.id,
                                                    translucent: true,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                      if (_showSteps)
                                        ConstrainedBox(
                                          constraints: BoxConstraints(
                                            maxHeight: (size.height * .28)
                                                .clamp(80, 320),
                                          ),
                                          child: SingleChildScrollView(
                                            controller: _stepScroll,
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                if (focused != null)
                                                  KeyedSubtree(
                                                    key: const Key(
                                                      'kitchen-3d-step',
                                                    ),
                                                    child: focused,
                                                  )
                                                else if (selected != null &&
                                                    widget.stationDetails !=
                                                        null)
                                                  KeyedSubtree(
                                                    key: const Key(
                                                      'kitchen-3d-step',
                                                    ),
                                                    child:
                                                        widget.stationDetails!(
                                                          selected,
                                                        ),
                                                  )
                                                else
                                                  const Padding(
                                                    padding:
                                                        EdgeInsets.symmetric(
                                                          vertical: 5,
                                                        ),
                                                    child: Text(
                                                      '点工位查看做法和计时',
                                                    ),
                                                  ),
                                                ExpansionTile(
                                                  title: const Text('整桌工序列表'),
                                                  children: [
                                                    for (final (index, step)
                                                        in widget
                                                            .stepGuide
                                                            .indexed)
                                                      CookingStepRow(
                                                        number: index + 1,
                                                        step: step,
                                                        compact: true,
                                                        translucent: true,
                                                        onTap: () => _select(
                                                          step.station,
                                                          taskId: step.id,
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                                if (widget.mealTools != null)
                                                  widget.mealTools!,
                                              ],
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                      return ClipRRect(
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(26),
                        ),
                        child: wechefMood.reduceMotion
                            ? sheetBody
                            : BackdropFilter(
                                filter: ImageFilter.blur(
                                  sigmaX: 10,
                                  sigmaY: 10,
                                ),
                                child: sheetBody,
                              ),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ],
  );
}

typedef _Point3 = ({double x, double y, double z});
typedef _ScreenPoint = ({Offset point, double depth});
typedef _Face = ({
  List<_Point3> vertices,
  Color color,
  String? station,
  int layer,
});
typedef _Projection = ({
  Path path,
  double depth,
  Color color,
  String? station,
  int layer,
});

typedef _RoomPrimitive = ({
  String section,
  String kind,
  int layer,
  Color color,
  List<double> points,
});

class _RoomDefinition {
  const _RoomDefinition(
    this.background,
    this.window,
    this.shapes,
    this.fixtures,
  );
  final List<Color> background;
  final _Point3 window;
  final List<_RoomPrimitive> shapes;
  final Map<String, List<_RoomPrimitive>> fixtures;

  static Color color(String hex) {
    final value = int.parse(hex, radix: 16);
    return Color(
      hex.length == 6
          ? (0xff000000 | value)
          : ((value & 255) << 24) | (value >> 8),
    );
  }

  static final load = _read();
  static Future<_RoomDefinition?> _read() async {
    try {
      final raw = jsonDecode(
        await rootBundle.loadString('assets/kitchen_room.json'),
      ) as Map;
      if (raw['version'] != 1) return null;
      final point = (raw['windowLight'] as List).cast<num>();
      List<_RoomPrimitive> shapes(String sectionName, Object? source) => [
        for (final shape in (source as List).cast<List>())
          (
            section: sectionName,
            kind: shape[0] as String,
            layer: shape[1] as int,
            color: color(shape[2] as String),
            points: (shape[3] as List)
                .cast<num>()
                .map((value) => value.toDouble())
                .toList(),
          ),
      ];
      return _RoomDefinition(
        (raw['background'] as List).cast<String>().map(color).toList(),
        (
          x: point[0].toDouble(),
          y: point[1].toDouble(),
          z: point[2].toDouble(),
        ),
        [
          for (final entry in (raw['sections'] as Map).entries)
            ...shapes(entry.key as String, entry.value),
        ],
        {
          for (final entry in (raw['fixtures'] as Map? ?? const {}).entries)
            entry.key as String: shapes(entry.key as String, entry.value),
        },
      );
    } catch (_) {
      return null;
    }
  }
}

class _KitchenPainter extends CustomPainter {
  _KitchenPainter(
    this.stations,
    this._model,
    this.selected,
    this.yaw,
    this.pitch,
    this.zoom,
    this.immersive,
    this.lighting,
    this.skin,
  );

  final List<KitchenStation> stations;
  final _KitchenModel _model;
  final String? selected;
  final double yaw, pitch, zoom;
  final bool immersive;
  final KitchenLighting lighting;
  final KitchenSkin skin;
  late final _cosYaw = math.cos(yaw);
  late final _sinYaw = math.sin(yaw);
  late final _cosPitch = math.cos(pitch);
  late final _sinPitch = math.sin(pitch);

  _ScreenPoint _project(_Point3 p, Size size) {
    final across = p.x * _cosYaw - p.z * _sinYaw;
    final toward = p.x * _sinYaw + p.z * _cosYaw;
    final elevation = p.y * _cosPitch - toward * _sinPitch;
    final depth = toward * _cosPitch + p.y * _sinPitch;
    final portrait = immersive && size.width < size.height * .8;
    final scale =
        math.min(
          size.width / (portrait ? 7.6 : 10.5),
          size.height / (immersive ? 5.55 : 8.4),
        ) *
        zoom;
    final horizon = portrait
        ? .39
        : immersive
        ? .54
        : .60;
    final perspective = 17 / (17 - depth);
    return (
      point: Offset(
        size.width / 2 + across * scale * perspective,
        size.height * horizon - elevation * scale * perspective,
      ),
      depth: depth,
    );
  }

  List<_Projection> _faces(Size size) {
    final key = (size, yaw, pitch, zoom, immersive);
    if (_model.projectionKey == key && _model.projected != null) {
      return _model.projected!;
    }
    final projection =
        _model.faces.map((face) {
          final projected = face.vertices
              .map((point) => _project(point, size))
              .toList();
          final path = Path()
            ..addPolygon(projected.map((point) => point.point).toList(), true);
          return (
            path: path,
            depth:
                projected.fold(0.0, (sum, p) => sum + p.depth) /
                projected.length,
            color: face.color,
            station: face.station,
            layer: face.layer,
          );
        }).toList()..sort((a, b) {
          final layer = a.layer.compareTo(b.layer);
          return layer == 0 ? a.depth.compareTo(b.depth) : layer;
        });
    _model.projectionKey = key;
    return _model.projected = projection;
  }

  Iterable<({KitchenStation station, _ScreenPoint position})> _markers(
    Size size,
  ) sync* {
    for (final station in stations) {
      if (_model.markers[station.id] case final point?) {
        yield (station: station, position: _project(point, size));
      }
    }
  }

  String? stationAt(Offset point, Size size) {
    var closest = 19.0;
    String? hit;
    for (final mark in _markers(size)) {
      final distance = (mark.position.point - point).distance;
      if (distance < closest) {
        hit = mark.station.id;
        closest = distance;
      }
    }
    if (hit != null) return hit;
    for (final face in _faces(size).reversed) {
      if (face.path.contains(point)) return face.station;
    }
    return null;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final darkMood =
        lighting == KitchenLighting.night || skin == KitchenSkin.walnutNight;
    final bgColors = switch ((skin, lighting)) {
      (KitchenSkin.walnutNight, KitchenLighting.morning) => const [
        Color(0xFF342B26),
        Color(0xFF261F1B),
        Color(0xFF181412),
      ],
      (KitchenSkin.walnutNight, KitchenLighting.dusk) => const [
        Color(0xFF3E2B22),
        Color(0xFF281C16),
        Color(0xFF15100E),
      ],
      (KitchenSkin.walnutNight, KitchenLighting.night) => const [
        Color(0xFF1D1A19),
        Color(0xFF151312),
        Color(0xFF0E0C0B),
      ],
      (KitchenSkin.mistBlue, KitchenLighting.morning) => const [
        Color(0xFFE6EFF4),
        Color(0xFFD5E2EA),
        Color(0xFFB9CAD6),
      ],
      (KitchenSkin.mistBlue, KitchenLighting.dusk) => const [
        Color(0xFFE8CDB5),
        Color(0xFFC29E84),
        Color(0xFF6B5850),
      ],
      (_, KitchenLighting.morning) => const [
        Color(0xFFF3EEE4),
        Color(0xFFE6DEC9),
        Color(0xFFC9BEA8),
      ],
      (_, KitchenLighting.dusk) => const [
        Color(0xFFE8C39E),
        Color(0xFFBE8D66),
        Color(0xFF634634),
      ],
      (_, KitchenLighting.night) => const [
        Color(0xFF1E2630),
        Color(0xFF161C24),
        Color(0xFF0E131A),
      ],
    };
    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: bgColors,
        stops: const [0, .58, 1],
      ).createShader(bounds);
    canvas.drawRect(bounds, paint);
    paint.shader = null;

    Color applyLight(Color c) => switch (lighting) {
      KitchenLighting.morning => skin == KitchenSkin.walnutNight
          ? Color.lerp(c, const Color(0xFF2B211B), .10)!
          : Color.lerp(c, const Color(0xFFFFFBF4), .10)!,
      KitchenLighting.dusk => Color.lerp(c, const Color(0xFFE89A58), .16)!,
      KitchenLighting.night => Color.lerp(c, const Color(0xFF1A1D22), .36)!,
    };

    for (final face in _faces(size)) {
      paint.color = applyLight(face.color);
      canvas.drawPath(face.path, paint);
    }
    if (_model.room?.window case final window?) {
      final light = _project(window, size).point;
      final radius = size.shortestSide * .48;
      final glowColors = switch (lighting) {
        KitchenLighting.morning => skin == KitchenSkin.mistBlue
            ? const [
                Color(0x64FFFFFF),
                Color(0x30E4F2FA),
                Color(0x00E4F2FA),
              ]
            : const [
                Color(0x58FFFBF0),
                Color(0x28F6ECDC),
                Color(0x00F6ECDC),
              ],
        KitchenLighting.dusk => const [
          Color(0x78FFCA88),
          Color(0x45F29E56),
          Color(0x00F29E56),
        ],
        KitchenLighting.night => const [
          Color(0x38587CA8),
          Color(0x18344B68),
          Color(0x001A2432),
        ],
      };
      paint.shader = RadialGradient(
        colors: glowColors,
        stops: const [0, .42, 1],
      ).createShader(Rect.fromCircle(center: light, radius: radius));
      canvas.drawRect(bounds, paint);
      paint.shader = null;

      // Diagonal sunlit window beam across counter & floor in morning/dusk
      if (lighting != KitchenLighting.night && skin != KitchenSkin.walnutNight) {
        final beamStartA = _project((x: -4.1, y: 4.1, z: -2.9), size).point;
        final beamStartB = _project((x: -1.1, y: 4.1, z: -2.9), size).point;
        final beamEndB = _project((x: 1.9, y: 0.05, z: 2.3), size).point;
        final beamEndA = _project((x: -1.4, y: 0.05, z: 2.3), size).point;
        final beamPath = Path()
          ..moveTo(beamStartA.dx, beamStartA.dy)
          ..lineTo(beamStartB.dx, beamStartB.dy)
          ..lineTo(beamEndB.dx, beamEndB.dy)
          ..lineTo(beamEndA.dx, beamEndA.dy)
          ..close();
        paint.shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: lighting == KitchenLighting.dusk
              ? const [Color(0x2EFFC982), Color(0x00FFC982)]
              : const [Color(0x24FFFDF4), Color(0x00FFFDF4)],
        ).createShader(bounds);
        canvas.drawPath(beamPath, paint);
        paint.shader = null;
      }
    }
    // Warm under-cabinet LED strip wash across the backsplash
    if (darkMood || lighting == KitchenLighting.dusk) {
      final stripCenter = _project((x: -0.3, y: 2.15, z: -2.55), size).point;
      paint.shader = RadialGradient(
        colors: darkMood
            ? const [Color(0x88FFD08A), Color(0x36FFB15A), Color(0x00FFB15A)]
            : const [Color(0x48FFD89A), Color(0x18FFB866), Color(0x00FFB866)],
        stops: const [0, .46, 1],
      ).createShader(
        Rect.fromCircle(center: stripCenter, radius: size.shortestSide * .38),
      );
      canvas.drawRect(bounds, paint);
      paint.shader = null;
    }
    // Floating island toe-kick plinth LED glow for walnutNight / night
    if (darkMood) {
      final plinthLeft = _project((x: -2.3, y: 0.06, z: 1.62), size).point;
      final plinthRight = _project((x: 2.4, y: 0.06, z: 1.62), size).point;
      final plinthPaint = Paint()
        ..color = const Color(0xB8FFB86B)
        ..strokeWidth = 4.0
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);
      canvas.drawLine(plinthLeft, plinthRight, plinthPaint);
    }
    final markers = _markers(size).toList()
      ..sort((a, b) => a.position.depth.compareTo(b.position.depth));
    for (final mark in markers) {
      final point = mark.position.point;
      final station = mark.station;
      final warning = station.use == StationUse.expired;
      final complete = station.use == StationUse.complete;
      final radius = warning || complete ? 8.0 : 5.5;
      if ((station.kind == 'burner' ||
              station.kind == 'oven' ||
              station.kind == 'microwave') &&
          (station.use == StationUse.running ||
              station.use == StationUse.expired ||
              station.use == StationUse.paused)) {
        final glowColor = switch (station.use) {
          StationUse.expired => const Color(0x88FF5522),
          StationUse.paused => const Color(0x78E6A23C),
          _ => const Color(0x80FF8C42),
        };
        canvas.drawCircle(
          point,
          radius + 9,
          Paint()
            ..color = glowColor
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
        );
      }
      if (station.use == StationUse.running &&
          const {'wok', 'rice_cooker', 'steamer', 'stockpot'}.contains(
            station.kind,
          )) {
        final steam = Paint()
          ..strokeWidth = 2.1
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..shader =
              const LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [Color(0xB8FFF3D7), Color(0x00FFF3D7)],
              ).createShader(
                Rect.fromLTRB(
                  point.dx - 20,
                  point.dy - 27,
                  point.dx + 20,
                  point.dy + 12,
                ),
              );
        for (final dx in [-8, 7]) {
          final path = Path()
            ..moveTo(point.dx + dx, point.dy + 12)
            ..cubicTo(
              point.dx + dx + 11,
              point.dy + 2,
              point.dx + dx - 5,
              point.dy - 12,
              point.dx + dx + 5,
              point.dy - 25,
            );
          canvas.drawPath(path, steam);
        }
      }
      if (station.id == selected) {
        paint.color = const Color(0xFF203D42);
        canvas.drawCircle(point, radius + 5, paint);
      }
      paint.color = const Color(0xFFFFFDF7);
      canvas.drawCircle(point, radius + 2, paint);
      paint.color = station.use.color;
      canvas.drawCircle(point, radius, paint);
      if (warning) {
        paint.color = const Color(0xFFFFFDF7);
        canvas.drawRect(
          Rect.fromCenter(
            center: point.translate(0, -1.5),
            width: 2,
            height: 5,
          ),
          paint,
        );
        canvas.drawCircle(point.translate(0, 3), 1, paint);
      }
      if (complete) {
        final tick = Path()
          ..moveTo(point.dx - 4, point.dy)
          ..lineTo(point.dx - 1, point.dy + 3)
          ..lineTo(point.dx + 4, point.dy - 3);
        canvas.drawPath(
          tick,
          Paint()
            ..color = const Color(0xFFFFFDF7)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6
            ..strokeCap = StrokeCap.round,
        );
      }
    }
    for (final mark in markers) {
      if (mark.station.id != selected) continue;
      final label = TextPainter(
        text: TextSpan(
          text: mark.station.displayName,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Color(0xFFFFF2DB),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: size.width - 28);
      final point = mark.position.point;
      final left = (point.dx - label.width / 2).clamp(
        11.0,
        size.width - label.width - 11,
      );
      final top = math.max(4.0, point.dy - 42);
      paint.color = Wc.accent;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left - 8, top - 4, label.width + 16, label.height + 8),
          const Radius.circular(8),
        ),
        paint,
      );
      label.paint(canvas, Offset(left, top));
      label.dispose();
      break;
    }
  }

  @override
  bool shouldRepaint(covariant _KitchenPainter old) =>
      old._model != _model ||
      old.stations.length != stations.length ||
      stations.asMap().entries.any(
        (entry) =>
            old.stations[entry.key].use != entry.value.use ||
            old.stations[entry.key].label != entry.value.label,
      ) ||
      old.selected != selected ||
      old.yaw != yaw ||
      old.pitch != pitch ||
      old.zoom != zoom ||
      old.lighting != lighting ||
      old.skin != skin;
}

class _KitchenModel {
  _KitchenModel(
    List<KitchenStation> stations,
    KitchenEquipment equipment,
    this.room,
    this.skin,
  ) {
    final cream = switch (skin) {
      KitchenSkin.creamOak => const Color(0xFFF5EFE4),
      KitchenSkin.mistBlue => const Color(0xFFF4F6F7),
      KitchenSkin.walnutNight => const Color(0xFFC9BCAA),
    };
    const metal = Color(0xFF716855);
    const dark = Color(0xFF403734);
    if (room case final asset?) {
      for (final primitive in asset.shapes) {
        _layer = primitive.layer;
        final p = primitive.points;
        final tinted = _skinColor(primitive.section, primitive.color, skin);
        switch (primitive.kind) {
          case 'box':
            _box(p[0], p[1], p[2], p[3], p[4], p[5], tinted);
          case 'round':
            _round(p[0], p[1], p[2], p[3], p[4], p[5], tinted);
          case 'face':
            _face(
              [
                for (var i = 0; i < p.length; i += 3)
                  _p(p[i], p[i + 1], p[i + 2]),
              ],
              tinted,
              null,
            );
        }
      }
    } else {
      final floorColor = switch (skin) {
        KitchenSkin.creamOak => const Color(0xFFC99B6D),
        KitchenSkin.mistBlue => const Color(0xFFD4B28C),
        KitchenSkin.walnutNight => const Color(0xFF4D3628),
      };
      final wallColor = switch (skin) {
        KitchenSkin.creamOak => const Color(0xFFF2ECE0),
        KitchenSkin.mistBlue => const Color(0xFFF1F5F6),
        KitchenSkin.walnutNight => const Color(0xFF3A3431),
      };
      final cabinetColor = switch (skin) {
        KitchenSkin.creamOak => const Color(0xFFD5B187),
        KitchenSkin.mistBlue => const Color(0xFF8EA9BA),
        KitchenSkin.walnutNight => const Color(0xFF4E3425),
      };
      _box(-4.87, -.12, -3.28, 9.74, .10, 6.7, floorColor);
      _layer = 2;
      _box(-4.88, 0, -3.36, 9.76, 4.91, .19, wallColor);
      _layer = 20;
      _box(-4.39, .06, -2.88, 8.78, 1.25, 1.64, cabinetColor);
      _box(-4.44, 1.31, -2.90, 8.88, .16, 1.75, cream);
      _layer = 40;
      _box(-2.38, .06, .04, 4.93, 1.01, 1.53, cabinetColor);
      _box(-2.48, 1.06, -.09, 5.14, .17, 1.83, cream);
    }
    _layer = 50;
    final plates = switch (equipment.tableware) {
      KitchenTableware.porcelain => const Color(0xFFFDF6E8),
      KitchenTableware.celadon => const Color(0xFF7BA497),
      KitchenTableware.wood => const Color(0xFFC17E4D),
    };
    final plate = stations.where((s) => s.kind == 'plate').firstOrNull?.id;
    _round(1.43, 1.23, .60, .51, .06, .55, plates, plate);
    _round(1.43, 1.285, .60, .38, .015, .37, _shade(plates, .89), plate);
    _round(2.03, 1.23, 1.25, .23, .15, .31, plates, plate);
    _box(1.96, 1.23, .28, .035, .045, .68, dark);
    _box(2.10, 1.23, .30, .035, .045, .68, dark);

    const fixtures = <String, (double, double, double)>{
      'wok': (-1.48, 1.24, .69),
      'steamer': (-.13, 1.24, .63),
      'rice_cooker': (2.96, 1.48, -2.12),
      'microwave': (1.57, 1.47, -2.27),
      'oven': (2.48, .21, -1.03),
      'prep_bowl': (-.82, 1.23, 1.42),
      'sink': (-3.66, 1.23, .84),
      'frying_pan': (-3.81, 1.23, .37),
      'stockpot': (-3.39, 1.23, 1.65),
      'air_fryer': (.78, 2.72, -2.66),
      'pressure_cooker': (1.77, 2.72, -2.66),
      'blender': (2.81, 2.72, -2.66),
      'kettle': (3.88, 2.72, -2.66),
    };
    final groups = <String, List<String>>{};
    for (final station in stations) {
      groups.putIfAbsent(station.kind, () => []).add(station.id);
    }
    if (const {'sink', 'frying_pan', 'stockpot'}.any(groups.containsKey)) {
      _layer = 40;
      _box(-4.42, .08, -.12, 1.78, 1.05, 2.34, const Color(0xFFAC7F53));
      _box(-4.50, 1.12, -.19, 1.87, .11, 2.47, cream);
    }
    final burnerStations = stations
        .where((s) => s.kind == 'burner')
        .toList();
    final burnerXs = switch (burnerStations.length) {
      0 => const <double>[],
      1 => const [-2.22],
      2 => const [-2.74, -1.70],
      _ => [for (var i = 0; i < burnerStations.length; i++) -3.26 + i * 1.04],
    };
    if (burnerStations.isNotEmpty) {
      _layer = 29;
      final leftEdge = burnerXs.first - .52;
      final rightEdge = burnerXs.last + .52;
      _box(
        leftEdge,
        1.47,
        -2.46,
        rightEdge - leftEdge,
        .07,
        .98,
        dark,
      );
    }

    // Track burner occupancy so stovetop cookware (wok/steamer/stockpot) sits
    // on free burners with distinct IDs and overflows cleanly to standby space.
    final burnerSlotById = <String, ({double x, double z})>{};
    for (var i = 0; i < burnerStations.length; i++) {
      burnerSlotById[burnerStations[i].id] = (x: burnerXs[i], z: -1.96);
    }
    final usedBurnerIds = <String>{};
    final potBurnerAssignment = <String, ({double x, double z})>{};
    final stovetopPots = stations
        .where((s) => const {'wok', 'steamer', 'stockpot'}.contains(s.kind))
        .toList();
    for (final pot in stovetopPots) {
      final explicit = pot.burnerId;
      if (explicit != null &&
          burnerSlotById.containsKey(explicit) &&
          usedBurnerIds.add(explicit)) {
        potBurnerAssignment[pot.id] = burnerSlotById[explicit]!;
      }
    }
    bool isActiveUse(StationUse use) =>
        use == StationUse.running ||
        use == StationUse.expired ||
        use == StationUse.paused;
    for (final activeOnly in [true, false]) {
      for (final pot in stovetopPots) {
        if (potBurnerAssignment.containsKey(pot.id)) continue;
        if (activeOnly && !isActiveUse(pot.use)) continue;
        final freeBurner = burnerStations
            .where((b) => !usedBurnerIds.contains(b.id))
            .firstOrNull;
        if (freeBurner != null && usedBurnerIds.add(freeBurner.id)) {
          potBurnerAssignment[pot.id] = burnerSlotById[freeBurner.id]!;
        }
      }
    }
    const standbyPotSlots = <(double, double, double)>[
      (-1.48, 1.24, .69),
      (-.13, 1.24, .63),
      (-1.95, 1.24, 1.25),
      (-.68, 1.24, 1.25),
      (-3.39, 1.23, 1.65),
      (-2.55, 1.24, .65),
      (-1.12, 1.24, .18),
      (.38, 1.24, .18),
      (-2.15, 1.24, .18),
    ];
    var nextStandbyIdx = 0;
    var burner = 0;
    var ovenIdx = 0;
    for (final station in stations) {
      final id = station.id;
      _layer =
          const {
            'wok',
            'steamer',
            'prep',
            'plate',
            'board',
            'prep_bowl',
            'sink',
            'frying_pan',
            'stockpot',
          }.contains(station.kind)
          ? 50
          : 30;
      var handledMultiLayout = false;
      switch (station.kind) {
        case 'prep':
          markers[id] = _p(-.12, 1.02, 1.77);
          if (stations.any((item) => item.kind == 'board')) break;
          _cuttingBoard(.41, id, marker: false);
        case 'board':
          _cuttingBoard(.41, id);
        case 'sink':
          markers[id] = _p(-3.66, 1.70, .84);
          if (_fixture(station.kind, fixtures['sink']!, id)) break;
          _box(-4.12, 1.23, .43, .87, .052, .73, metal, id);
          _box(-4.01, 1.282, .56, .64, .012, .51, dark, id);
          _box(-3.99, 1.28, .48, .07, .30, .07, const Color(0xFFD6AB69), id);
          _box(-3.99, 1.52, .48, .29, .055, .07, const Color(0xFFD6AB69), id);
        case 'prep_bowl':
          markers[id] = _p(-.82, 1.70, 1.42);
          if (_fixture(station.kind, fixtures['prep_bowl']!, id)) break;
          _round(-.82, 1.23, 1.42, .13, .15, .24, const Color(0xFFBD8558), id);
          _round(
            -.82,
            1.38,
            1.42,
            .217,
            .012,
            .217,
            const Color(0xFFE5BA83),
            id,
          );
        case 'plate':
          markers[id] = _p(1.55, 1.63, .70);
        case 'burner':
          final x = burnerXs[burner++];
          final gas = equipment.stove == KitchenStove.gas;
          markers[id] = _p(x, 1.88, -1.52);
          if (_fixture(gas ? 'gas' : 'induction', (x, 1.47, -1.96), id)) break;
          _box(x - .44, 1.50, -2.40, .88, .06, .88, dark, id);
          _round(x, 1.56, -1.96, .36, gas ? .07 : .018, .35, metal, id);
          _round(x, gas ? 1.63 : 1.58, -1.96, .22, .018, .22, dark, id);
          _round(x, 1.56, -1.56, .06, .05, .06, cream, id);
        case 'wok':
          handledMultiLayout = true;
          final assigned = potBurnerAssignment[id];
          final (wx, wy, wz) = assigned != null
              ? (assigned.x, 1.64, assigned.z)
              : standbyPotSlots[nextStandbyIdx++ % standbyPotSlots.length];
          markers[id] = _p(wx, wy + .74, wz);
          if (_fixture(station.kind, (wx, wy, wz), id)) break;
          _round(wx, wy, wz, .28, .31, .48, dark, id);
          _round(wx, wy + .30, wz, .46, .025, .46, metal, id);
          _box(wx - .18, wy + .22, wz + .36, .11, .08, .40, dark, id);
        case 'steamer':
          handledMultiLayout = true;
          final assigned = potBurnerAssignment[id];
          final (sx, sy, sz) = assigned != null
              ? (assigned.x, 1.64, assigned.z)
              : standbyPotSlots[nextStandbyIdx++ % standbyPotSlots.length];
          markers[id] = _p(sx, sy + .92, sz);
          if (_fixture(station.kind, (sx, sy, sz), id)) break;
          _round(sx, sy, sz, .34, .46, .35, metal, id);
          _round(sx, sy + .45, sz, .37, .10, .30, cream, id);
          _round(sx, sy + .55, sz, .075, .085, .075, dark, id);
        case 'rice_cooker':
          markers[id] = _p(2.96, 2.53, -2.12);
          if (_fixture(station.kind, fixtures['rice_cooker']!, id)) break;
          _round(2.96, 1.48, -2.12, .44, .59, .44, const Color(0xFFA6A17C), id);
          _round(
            2.96,
            1.55,
            -2.12,
            .446,
            .031,
            .446,
            const Color(0xFFC5AF7C),
            id,
          );
          _round(2.96, 2.07, -2.12, .45, .11, .42, cream, id);
          _box(2.82, 1.73, -1.708, .27, .12, .05, dark, id);
        case 'microwave':
          markers[id] = _p(1.57, 2.45, -2.17);
          if (_fixture(station.kind, fixtures['microwave']!, id)) break;
          _box(.90, 1.47, -2.69, 1.35, .62, .83, cream, id);
          _box(1.02, 1.57, -1.855, .88, .42, .035, dark, id);
          _box(1.98, 1.61, -1.854, .12, .32, .045, metal, id);
        case 'oven':
          handledMultiLayout = true;
          final ox = 2.48 - ovenIdx++ * 1.32;
          markers[id] = _p(ox, 1.11, -.80);
          if (_fixture(station.kind, (ox, .21, -1.03), id)) break;
          _box(ox - .59, .21, -1.161, 1.14, .99, .14, dark, id);
          _box(ox - .48, .36, -1.018, .90, .54, .045, metal, id);
          _box(ox - .49, .94, -1.012, .91, .045, .09, cream, id);
        case 'stockpot':
          handledMultiLayout = true;
          final assigned = potBurnerAssignment[id];
          final (tx, ty, tz) = assigned != null
              ? (assigned.x, 1.64, assigned.z)
              : standbyPotSlots[nextStandbyIdx++ % standbyPotSlots.length];
          markers[id] = _p(tx, ty + .78, tz);
          // Terracotta enameled Dutch oven memory anchor (#B44932)
          _round(tx, ty, tz, .34, .40, .36, Wc.terracotta, id);
          _round(tx, ty + .40, tz, .37, .08, .31, Wc.terracotta, id);
          _round(tx, ty + .48, tz, .07, .07, .06, Wc.oak, id);
        default:
          if (fixtures[station.kind] case final origin?) {
            final (x, y, z) = origin;
            markers[id] = _p(
              x,
              y + (station.kind == 'frying_pan' ? .30 : .79),
              z,
            );
            _fixture(station.kind, origin, id);
          }
      }
      if (!handledMultiLayout) {
        if (fixtures[station.kind] case final origin?) {
          final peers = groups[station.kind]!;
          if (peers.length == 1) continue;
          final index = peers.indexOf(id);
          final (x, y, z) = origin;
          final across = (peers.length == 2 ? index : index % 2) - .5;
          final depth = peers.length < 3 ? 0 : index ~/ 2 - .5;
          _Point3 move(_Point3 point) => _p(
            x + (point.x - x) * .52 + across * .62,
            y + (point.y - y) * .52,
            z + (point.z - z) * .52 + depth * .53,
          );
          for (var i = faces.length - 1; i >= 0 && faces[i].station == id; i--) {
            final face = faces[i];
            faces[i] = (
              vertices: face.vertices.map(move).toList(),
              color: face.color,
              station: id,
              layer: face.layer,
            );
          }
          if (markers[id] case final marker?) markers[id] = move(marker);
        }
      }
    }
  }

  bool _fixture(String kind, (double, double, double) origin, String station) {
    final mesh = room?.fixtures[kind];
    if (mesh == null) return false;
    final (x, y, z) = origin;
    final base = _layer;
    for (final shape in mesh) {
      _layer = base + shape.layer;
      final p = shape.points;
      if (shape.kind == 'box') {
        _box(
          x + p[0],
          y + p[1],
          z + p[2],
          p[3],
          p[4],
          p[5],
          shape.color,
          station,
        );
      } else {
        _face(
          [
            for (var i = 0; i < p.length; i += 3)
              _p(x + p[i], y + p[i + 1], z + p[i + 2]),
          ],
          shape.color,
          station,
        );
      }
    }
    _layer = base;
    return true;
  }

  void _cuttingBoard(double x, String id, {bool marker = true}) {
    _box(x - .25, 1.24, .87, 1.02, .065, .59, const Color(0xFFE4BA81), id);
    _box(x - .10, 1.30, 1.03, .19, .102, .13, const Color(0xFF789057), id);
    _box(x + .10, 1.30, 1.13, .12, .078, .14, const Color(0xFFB97446), id);
    _box(x + .24, 1.30, 1.02, .34, .028, .075, const Color(0xFF756C58), id);
    if (marker) markers[id] = _p(x + .25, 1.67, 1.16);
  }

  final _RoomDefinition? room;
  final KitchenSkin skin;

  static Color _skinColor(String section, Color base, KitchenSkin skin) {
    final alpha = base.a;
    if (alpha < 0.99) {
      return switch (skin) {
        KitchenSkin.walnutNight =>
          Color.lerp(base, const Color(0xFF28201B), .48)!.withValues(alpha: alpha),
        KitchenSkin.mistBlue =>
          Color.lerp(base, const Color(0xFFF2F8FC), .22)!.withValues(alpha: alpha),
        KitchenSkin.creamOak =>
          Color.lerp(base, const Color(0xFFFFFAF0), .18)!.withValues(alpha: alpha),
      };
    }
    final luma = base.computeLuminance();
    return switch (skin) {
      KitchenSkin.creamOak => switch (section) {
        'plaster and handmade tiles' =>
          Color.lerp(base, const Color(0xFFF7F2E8), luma > 0.45 ? .58 : .32)!,
        'counter cabinetry and work table' => luma > 0.48
            ? Color.lerp(base, const Color(0xFFF8F4EC), .52)!
            : Color.lerp(base, const Color(0xFFD4AD80), .44)!,
        'walnut shelving and ceramics' => luma < 0.35
            ? Color.lerp(base, const Color(0xFFC99D6F), .42)!
            : Color.lerp(base, const Color(0xFFF5EFE4), .30)!,
        'oak floor and daylight' =>
          Color.lerp(base, const Color(0xFFD1A475), .32)!,
        _ => base,
      },
      KitchenSkin.mistBlue => switch (section) {
        'plaster and handmade tiles' =>
          Color.lerp(base, const Color(0xFFF3F7F9), luma > 0.45 ? .66 : .35)!,
        'counter cabinetry and work table' => luma > 0.52
            ? Color.lerp(base, const Color(0xFFE3C49B), .42)!
            : Color.lerp(base, const Color(0xFF8AA8BC), .68)!,
        'walnut shelving and ceramics' => luma < 0.35
            ? Color.lerp(base, const Color(0xFFCFA272), .48)!
            : Color.lerp(base, const Color(0xFFF4F7F9), .35)!,
        'oak floor and daylight' =>
          Color.lerp(base, const Color(0xFFD8B994), .38)!,
        'garden window and linen' =>
          Color.lerp(base, const Color(0xFFDCEEF5), .24)!,
        _ => base,
      },
      KitchenSkin.walnutNight => switch (section) {
        'plaster and handmade tiles' =>
          Color.lerp(base, const Color(0xFF3E3834), .68)!,
        'counter cabinetry and work table' => luma > 0.52
            ? Color.lerp(base, const Color(0xFFC8BCA9), .48)!
            : Color.lerp(base, const Color(0xFF472E20), .64)!,
        'walnut shelving and ceramics' => luma < 0.40
            ? Color.lerp(base, const Color(0xFF442C1F), .58)!
            : Color.lerp(base, const Color(0xFF9F8E7D), .42)!,
        'oak floor and daylight' =>
          Color.lerp(base, const Color(0xFF3F2B20), .62)!,
        'garden window and linen' =>
          Color.lerp(base, const Color(0xFF1F2D42), .68)!,
        'pendant and produce' =>
          Color.lerp(base, const Color(0xFF2B2420), .42)!,
        _ => Color.lerp(base, const Color(0xFF2B231E), .45)!,
      },
    };
  }
  (Size, double, double, double, bool)? projectionKey;
  List<_Projection>? projected;
  int _layer = 0;
  final faces = <_Face>[];
  final markers = <String, _Point3>{};

  _Point3 _p(double x, double y, double z) => (x: x, y: y, z: z);
  Color _shade(Color color, double amount) =>
      Color.lerp(Colors.black, color, amount)!;
  void _face(List<_Point3> points, Color color, String? station) => faces.add((
    vertices: points,
    color: color,
    station: station,
    layer: _layer,
  ));

  void _box(
    double x,
    double y,
    double z,
    double w,
    double h,
    double d,
    Color color, [
    String? station,
  ]) {
    final a = _p(x, y, z),
        b = _p(x + w, y, z),
        c = _p(x + w, y, z + d),
        e = _p(x, y, z + d);
    final aa = _p(x, y + h, z), bb = _p(x + w, y + h, z);
    final cc = _p(x + w, y + h, z + d), ee = _p(x, y + h, z + d);
    _face([aa, bb, cc, ee], color, station);
    _face([a, b, bb, aa], _shade(color, .81), station);
    _face([b, c, cc, bb], _shade(color, .74), station);
    _face([c, e, ee, cc], _shade(color, .90), station);
    _face([e, a, aa, ee], _shade(color, .85), station);
  }

  void _round(
    double x,
    double y,
    double z,
    double bottom,
    double height,
    double top,
    Color color, [
    String? station,
  ]) {
    const sides = 16;
    final lower = <_Point3>[], upper = <_Point3>[];
    for (var i = 0; i < sides; i++) {
      final angle = 2 * math.pi * i / sides;
      final dx = math.cos(angle), dz = math.sin(angle);
      lower.add(_p(x + bottom * dx, y, z + bottom * dz));
      upper.add(_p(x + top * dx, y + height, z + top * dz));
    }
    for (var i = 0; i < sides; i++) {
      final j = (i + 1) % sides;
      final tint = .86 + .10 * math.sin(2 * math.pi * (i + .5) / sides);
      _face(
        [lower[i], lower[j], upper[j], upper[i]],
        _shade(color, tint),
        station,
      );
    }
    _face(upper, color, station);
  }
}
