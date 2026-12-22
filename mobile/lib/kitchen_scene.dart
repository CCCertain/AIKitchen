import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

import 'kitchen_equipment.dart';
import 'cooking_step_list.dart';

const preparationStation = '备菜台';
const platingStation = '出餐台';

enum StationUse {
  idle('空闲', Color(0xFF52645C)),
  ready('可开始', Color(0xFF316458)),
  waiting('等待', Color(0xFF6C6559)),
  running('使用中', Color(0xFF28765E)),
  paused('暂停占用', Color(0xFF9B651B)),
  expired('到点待确认', Color(0xFFAF3C31)),
  queuedCheck('待检查', Color(0xFF9B651B)),
  held('同一步骤占用', Color(0xFF52645C)),
  complete('刚完成', Color(0xFF326747));

  const StationUse(this.label, this.color);
  final String label;
  final Color color;
}

class KitchenStation {
  const KitchenStation(this.id, this.kind, this.use, {this.label});
  final String id;
  final String kind;
  final StationUse use;
  final String? label;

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
  _RoomDefinition? _room;
  _KitchenModel? _geometry;
  String? _geometryKey;
  final _stepScroll = ScrollController();
  double get _defaultYaw => widget.immersive ? -.23 : -.31;
  double get _defaultPitch => widget.immersive ? .39 : .46;
  double get _defaultZoom => widget.immersive ? .94 : .92;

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
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant KitchenScene oldWidget) {
    super.didUpdateWidget(oldWidget);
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
      _showSteps = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.stations
        .where((station) => station.id == _selection)
        .firstOrNull;
    final geometryKey = [
      widget.equipment.stove.name,
      widget.equipment.tableware.name,
      for (final station in widget.stations)
        '${station.id}:${station.kind}:${station.label ?? ''}',
    ].join('/');
    if (_geometry == null || _geometryKey != geometryKey) {
      _geometry = _KitchenModel(widget.stations, widget.equipment, _room);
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
    );
    if (widget.immersive) return _immersive(painter, selected, context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('3D 厨房', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 6),
        _cameraControls(context),
        const SizedBox(height: 8),
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text('拖动旋转 · 双指缩放 · 点选工位'),
        ),
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = Size(
                constraints.maxWidth,
                (constraints.maxWidth * .82).clamp(240, 415),
              );
              return _surface(painter, size);
            },
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final station in widget.stations)
              _stationChip(station, selected?.id),
          ],
        ),
        if (selected != null && widget.stationDetails != null)
          KeyedSubtree(
            key: const Key('kitchen-3d-step'),
            child: widget.stationDetails!(selected),
          ),
      ],
    );
  }

  Widget _cameraControls(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final background = widget.immersive
        ? const Color(0xFF432F23)
        : scheme.surface;
    final foreground = widget.immersive
        ? const Color(0xFFFFF8EC)
        : scheme.onSurface;
    final style = OutlinedButton.styleFrom(
      backgroundColor: background,
      foregroundColor: foreground,
      side: BorderSide(color: foreground.withValues(alpha: .5)),
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      shape: const StadiumBorder(),
    );
    return Wrap(
      key: const ValueKey('kitchen-camera-controls'),
      spacing: 6,
      runSpacing: 2,
      children: [
        OutlinedButton(
          style: style,
          onPressed: () => setState(() => _yaw = (_yaw - .18).clamp(-.76, .76)),
          child: const Text('向左转'),
        ),
        OutlinedButton(
          style: style,
          onPressed: () => setState(() => _yaw = (_yaw + .18).clamp(-.76, .76)),
          child: const Text('向右转'),
        ),
        OutlinedButton(
          style: style,
          onPressed: () =>
              setState(() => _zoom = (_zoom * 1.13).clamp(.70, 1.50)),
          child: const Text('放大'),
        ),
        OutlinedButton(
          style: style,
          onPressed: () =>
              setState(() => _zoom = (_zoom / 1.13).clamp(.70, 1.50)),
          child: const Text('缩小'),
        ),
        OutlinedButton(
          style: style,
          onPressed: () => setState(() {
            _yaw = _defaultYaw;
            _pitch = _defaultPitch;
            _zoom = _defaultZoom;
          }),
          child: const Text('重置视角'),
        ),
      ],
    );
  }

  Widget _surface(_KitchenPainter painter, Size size) => Semantics(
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
          _pitch = (_pitch + details.focalPointDelta.dy * .006).clamp(.28, .90);
        }
      }),
      child: RepaintBoundary(
        child: CustomPaint(size: size, painter: painter),
      ),
    ),
  );

  Widget _stationChip(KitchenStation station, String? current) => ChoiceChip(
    key: ValueKey('station-${station.id}'),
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

  Widget _immersive(
    _KitchenPainter painter,
    KitchenStation? selected,
    BuildContext sceneContext,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ColoredBox(
        color: const Color(0xFF2A1C14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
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
                _surface(painter, size),
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: Material(
                    color: const Color(0xFFFFF7E9),
                    elevation: 14,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(18),
                    ),
                    child: SafeArea(
                      top: false,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: size.height * .82,
                        ),
                        child: SingleChildScrollView(
                          primary: false,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (final (index, step)
                                    in widget.stepGuide.take(3).indexed)
                                  CookingStepRow(
                                    key: ValueKey('kitchen-guide-${step.id}'),
                                    number: index + 1,
                                    label:
                                        widget.stepLabels[step.id] ??
                                        (index == 0
                                            ? widget.currentStepLabel
                                            : cookingStepLabels[index]),
                                    highlight:
                                        index == 0 ||
                                        widget.stepLabels[step.id]?.startsWith(
                                              '现在做',
                                            ) ==
                                            true,
                                    step: step,
                                    compact: true,
                                    onTap: () =>
                                        _select(step.station, taskId: step.id),
                                  ),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        widget.progress ?? '做饭工序',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: () => setState(
                                        () => _showSteps = !_showSteps,
                                      ),
                                      child: Text(_showSteps ? '收起工序' : '展开工序'),
                                    ),
                                  ],
                                ),
                                SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    children: [
                                      for (final station in widget.stations)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            right: 6,
                                          ),
                                          child: _stationChip(
                                            station,
                                            selected?.id,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                if (_showSteps)
                                  ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxHeight: (size.height * .28).clamp(
                                        80,
                                        320,
                                      ),
                                    ),
                                    child: SingleChildScrollView(
                                      controller: _stepScroll,
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          if (focused != null)
                                            KeyedSubtree(
                                              key: const Key('kitchen-3d-step'),
                                              child: focused,
                                            )
                                          else if (selected != null &&
                                              widget.stationDetails != null)
                                            KeyedSubtree(
                                              key: const Key('kitchen-3d-step'),
                                              child: widget.stationDetails!(
                                                selected,
                                              ),
                                            )
                                          else
                                            const Padding(
                                              padding: EdgeInsets.symmetric(
                                                vertical: 5,
                                              ),
                                              child: Text('点工位查看做法和计时'),
                                            ),
                                          ExpansionTile(
                                            title: const Text('整桌工序列表'),
                                            children: [
                                              for (final (index, step)
                                                  in widget.stepGuide.indexed)
                                                CookingStepRow(
                                                  number: index + 1,
                                                  step: step,
                                                  compact: true,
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
      List<_RoomPrimitive> shapes(Object? source) => [
        for (final shape in (source as List).cast<List>())
          (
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
          for (final section in (raw['sections'] as Map).values)
            ...shapes(section),
        ],
        {
          for (final entry in (raw['fixtures'] as Map? ?? const {}).entries)
            entry.key as String: shapes(entry.value),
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
  );

  final List<KitchenStation> stations;
  final _KitchenModel _model;
  final String? selected;
  final double yaw, pitch, zoom;
  final bool immersive;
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
        ? .52
        : immersive
        ? .64
        : .62;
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
    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors:
            _model.room?.background ??
            const [Color(0xFFEFD5AC), Color(0xFFA16B47), Color(0xFF4D3128)],
        stops: const [0, .6, 1],
      ).createShader(bounds);
    canvas.drawRect(bounds, paint);
    paint.shader = null;
    for (final face in _faces(size)) {
      paint.color = face.color;
      canvas.drawPath(face.path, paint);
    }
    if (_model.room?.window case final window?) {
      final light = _project(window, size).point;
      final radius = size.shortestSide * .40;
      paint.shader = const RadialGradient(
        colors: [Color(0x76FFF2BF), Color(0x4BFFDD92), Color(0x00FFCE79)],
        stops: [0, .31, 1],
      ).createShader(Rect.fromCircle(center: light, radius: radius));
      canvas.drawRect(bounds, paint);
      paint.shader = null;
    }
    final markers = _markers(size).toList()
      ..sort((a, b) => a.position.depth.compareTo(b.position.depth));
    for (final mark in markers) {
      final point = mark.position.point;
      final station = mark.station;
      final warning = station.use == StationUse.expired;
      final complete = station.use == StationUse.complete;
      final radius = warning || complete ? 8.0 : 5.5;
      if (station.use == StationUse.running &&
          const {'wok', 'rice_cooker', 'steamer'}.contains(station.kind)) {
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
      paint.color = const Color(0xE9402C20);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left - 8, top - 4, label.width + 16, label.height + 8),
          const Radius.circular(7),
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
      old.zoom != zoom;
}

class _KitchenModel {
  _KitchenModel(
    List<KitchenStation> stations,
    KitchenEquipment equipment,
    this.room,
  ) {
    const cream = Color(0xFFDEC199);
    const metal = Color(0xFF716855);
    const dark = Color(0xFF403734);
    if (room case final asset?) {
      for (final primitive in asset.shapes) {
        _layer = primitive.layer;
        final p = primitive.points;
        switch (primitive.kind) {
          case 'box':
            _box(p[0], p[1], p[2], p[3], p[4], p[5], primitive.color);
          case 'round':
            _round(p[0], p[1], p[2], p[3], p[4], p[5], primitive.color);
          case 'face':
            _face(
              [
                for (var i = 0; i < p.length; i += 3)
                  _p(p[i], p[i + 1], p[i + 2]),
              ],
              primitive.color,
              null,
            );
        }
      }
    } else {
      _box(-4.87, -.12, -3.28, 9.74, .10, 6.7, const Color(0xFFAA7448));
      _layer = 2;
      _box(-4.88, 0, -3.36, 9.76, 4.91, .19, const Color(0xFFD5AB79));
      _layer = 20;
      _box(-4.39, .06, -2.88, 8.78, 1.25, 1.64, const Color(0xFF9B653D));
      _box(-4.44, 1.31, -2.90, 8.88, .16, 1.75, cream);
      _layer = 40;
      _box(-2.38, .06, .04, 4.93, 1.01, 1.53, const Color(0xFFAA7B59));
      _box(-2.48, 1.06, -.09, 5.14, .17, 1.83, const Color(0xFFD8AE82));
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
    var burner = 0;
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
          final x = -3.26 + burner++ * 1.04;
          final gas = equipment.stove == KitchenStove.gas;
          markers[id] = _p(x, 2, -1.95);
          if (_fixture(gas ? 'gas' : 'induction', (x, 1.47, -1.96), id)) break;
          _box(x - .47, 1.47, -2.43, .94, .09, .95, dark, id);
          _round(x, 1.56, -1.96, .36, gas ? .07 : .018, .35, metal, id);
          _round(x, gas ? 1.63 : 1.58, -1.96, .22, .018, .22, dark, id);
          _round(x, 1.56, -1.56, .05, .045, .05, cream, id);
        case 'wok':
          markers[id] = _p(-1.48, 1.91, .69);
          if (_fixture(station.kind, fixtures['wok']!, id)) break;
          _round(-1.48, 1.24, .69, .30, .33, .54, dark, id);
          _round(-1.48, 1.56, .69, .51, .027, .51, metal, id);
          _box(-2.21, 1.46, .64, .46, .08, .115, dark, id);
        case 'steamer':
          markers[id] = _p(-.13, 2.17, .63);
          if (_fixture(station.kind, fixtures['steamer']!, id)) break;
          _round(-.13, 1.24, .63, .36, .48, .37, metal, id);
          _round(-.13, 1.70, .63, .39, .10, .31, cream, id);
          _round(-.13, 1.8, .63, .075, .085, .075, dark, id);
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
          markers[id] = _p(2.48, 1.11, -.80);
          if (_fixture(station.kind, fixtures['oven']!, id)) break;
          _box(1.89, .21, -1.161, 1.14, .99, .14, dark, id);
          _box(2.00, .36, -1.018, .90, .54, .045, metal, id);
          _box(1.99, .94, -1.012, .91, .045, .09, cream, id);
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
