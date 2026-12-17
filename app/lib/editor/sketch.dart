import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// Couleurs des traits : « ink » suit le thème (noir sur clair, blanc sur
/// sombre), les autres sont fixes.
Color strokeColor(BuildContext context, Object? c) => switch (c) {
      'red' => NColors.red,
      'gray' => const Color(0xFF858585),
      _ => context.nn.fg,
    };

List<double> _points(Map<String, dynamic> s) =>
    ((s['p'] as List?) ?? const []).map((e) => e is num ? e.toDouble() : 0.0).toList();

class SketchPainter extends CustomPainter {
  SketchPainter(this.strokes, this.colorOf, {this.current});
  final List<Map<String, dynamic>> strokes;
  final Color Function(Object?) colorOf;
  final Map<String, dynamic>? current;

  @override
  void paint(Canvas canvas, Size size) {
    for (final s in [...strokes, if (current != null) current!]) {
      final p = _points(s);
      if (p.length < 2) continue;
      final w = ((s['w'] as num?)?.toDouble() ?? 3) * size.width / 400;
      final paint = Paint()
        ..color = colorOf(s['c'])
        ..strokeWidth = math.max(1, w)
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke
        ..isAntiAlias = true;
      if (p.length == 2) {
        canvas.drawCircle(Offset(p[0] * size.width, p[1] * size.height), paint.strokeWidth / 2, paint..style = PaintingStyle.fill);
        continue;
      }
      final path = Path()..moveTo(p[0] * size.width, p[1] * size.height);
      for (var i = 2; i + 1 < p.length; i += 2) {
        path.lineTo(p[i] * size.width, p[i + 1] * size.height);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(SketchPainter old) => true;
}

/// Aperçu d'un croquis dans la page.
class SketchView extends StatelessWidget {
  const SketchView({super.key, required this.strokes, required this.ratio, this.background});
  final List<Map<String, dynamic>> strokes;
  final double ratio;
  final String? background; // chemin local de l'image de fond

  @override
  Widget build(BuildContext context) {
    final nn = context.nn;
    return LayoutBuilder(builder: (c, box) {
      final w = box.maxWidth;
      return Container(
        width: w,
        height: w * ratio,
        decoration: BoxDecoration(color: nn.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: nn.line)),
        clipBehavior: Clip.antiAlias,
        child: Stack(fit: StackFit.expand, children: [
          if (background != null && File(background!).existsSync()) Image.file(File(background!), fit: BoxFit.fill),
          if (background == null) CustomPaint(painter: _DotGrid(nn.line)),
          CustomPaint(painter: SketchPainter(strokes, (col) => strokeColor(context, col))),
          if (strokes.isEmpty)
            Center(
              child: Text('Toucher pour dessiner', style: TextStyle(color: nn.mid, fontSize: 13)),
            ),
        ]),
      );
    });
  }
}

class _DotGrid extends CustomPainter {
  _DotGrid(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    const step = 22.0;
    for (var y = step; y < size.height; y += step) {
      for (var x = step; x < size.width; x += step) {
        canvas.drawCircle(Offset(x, y), 1, p);
      }
    }
  }

  @override
  bool shouldRepaint(_DotGrid old) => old.color != color;
}

/// Résultat de l'écran de dessin.
class SketchResult {
  SketchResult(this.strokes, this.ratio);
  final List<Map<String, dynamic>> strokes;
  final double ratio;
}

/// Écran de dessin plein écran : stylo, couleurs, épaisseurs, gomme,
/// annuler / rétablir, tout effacer.
class SketchEditorScreen extends StatefulWidget {
  const SketchEditorScreen({super.key, required this.strokes, required this.ratio, this.background});
  final List<Map<String, dynamic>> strokes;
  final double ratio;
  final String? background;

  @override
  State<SketchEditorScreen> createState() => _SketchEditorScreenState();
}

class _SketchEditorScreenState extends State<SketchEditorScreen> {
  late List<Map<String, dynamic>> _strokes = [for (final s in widget.strokes) Map<String, dynamic>.from(s)];
  final List<List<Map<String, dynamic>>> _undo = [];
  final List<List<Map<String, dynamic>>> _redo = [];
  Map<String, dynamic>? _current;
  String _color = 'ink';
  double _width = 3;
  bool _eraser = false;
  Size _size = Size.zero;

  void _push() {
    _undo.add([for (final s in _strokes) Map<String, dynamic>.from(s)]);
    if (_undo.length > 60) _undo.removeAt(0);
    _redo.clear();
  }

  double _q(double v) => (v.clamp(0.0, 1.0) * 1000).roundToDouble() / 1000;

  void _start(Offset o) {
    if (_size.isEmpty) return;
    if (_eraser) {
      _push();
      _erase(o);
      if (_undo.isNotEmpty && _undo.last.length == _strokes.length) _undo.removeLast(); // rien effacé
      return;
    }
    _current = {
      'c': _color,
      'w': _width,
      'p': <double>[_q(o.dx / _size.width), _q(o.dy / _size.height)],
    };
    setState(() {});
  }

  void _move(Offset o) {
    if (_size.isEmpty) return;
    if (_eraser) {
      _erase(o);
      return;
    }
    final c = _current;
    if (c == null) return;
    final p = c['p'] as List<double>;
    final x = _q(o.dx / _size.width), y = _q(o.dy / _size.height);
    final dx = x - p[p.length - 2], dy = y - p[p.length - 1];
    if (dx * dx + dy * dy < 0.000004) return; // points trop proches : ignorés
    p.addAll([x, y]);
    setState(() {});
  }

  void _end() {
    final c = _current;
    if (c != null) {
      _push();
      _strokes.add(c);
      _current = null;
      setState(() {});
    }
  }

  /// Gomme : retire les traits qui passent à moins de 14 px du doigt.
  void _erase(Offset o) {
    const r = 14.0;
    final before = _strokes.length;
    _strokes.removeWhere((s) {
      final p = _points(s);
      for (var i = 0; i + 1 < p.length; i += 2) {
        final dx = p[i] * _size.width - o.dx, dy = p[i + 1] * _size.height - o.dy;
        if (dx * dx + dy * dy < r * r) return true;
      }
      return false;
    });
    if (_strokes.length != before) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final nn = context.nn;
    Widget colorDot(String c) => InkResponse(
          onTap: () => setState(() {
            _color = c;
            _eraser = false;
          }),
          child: Container(
            width: 30,
            height: 30,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              color: strokeColor(context, c),
              shape: BoxShape.circle,
              border: Border.all(color: !_eraser && _color == c ? NColors.red : nn.line, width: !_eraser && _color == c ? 3 : 1),
            ),
          ),
        );
    Widget widthDot(double w) => InkResponse(
          onTap: () => setState(() {
            _width = w;
            _eraser = false;
          }),
          child: Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: _width == w && !_eraser ? NColors.red : Colors.transparent, width: 2),
            ),
            child: Container(width: w * 2 + 2, height: w * 2 + 2, decoration: BoxDecoration(color: nn.fg, shape: BoxShape.circle)),
          ),
        );
    return Scaffold(
      appBar: AppBar(
        title: const Text('Croquis'),
        actions: [
          IconButton(
            tooltip: 'Annuler',
            onPressed: _undo.isEmpty
                ? null
                : () => setState(() {
                      _redo.add(_strokes);
                      _strokes = _undo.removeLast();
                    }),
            icon: const Icon(Icons.undo_rounded),
          ),
          IconButton(
            tooltip: 'Rétablir',
            onPressed: _redo.isEmpty
                ? null
                : () => setState(() {
                      _undo.add(_strokes);
                      _strokes = _redo.removeLast();
                    }),
            icon: const Icon(Icons.redo_rounded),
          ),
          IconButton(
            tooltip: 'Tout effacer',
            onPressed: _strokes.isEmpty
                ? null
                : () => setState(() {
                      _push();
                      _strokes = [];
                    }),
            icon: const Icon(Icons.delete_sweep_outlined),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(
              key: const ValueKey('sketch-done'),
              style: FilledButton.styleFrom(backgroundColor: NColors.red, foregroundColor: Colors.white),
              onPressed: () => Navigator.of(context).pop(SketchResult(_strokes, widget.ratio)),
              child: const Text('Terminé'),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: AspectRatio(
                  aspectRatio: 1 / widget.ratio,
                  child: LayoutBuilder(builder: (c, box) {
                    _size = Size(box.maxWidth, box.maxHeight);
                    return GestureDetector(
                      key: const ValueKey('sketch-canvas'),
                      onPanStart: (d) => _start(d.localPosition),
                      onPanUpdate: (d) => _move(d.localPosition),
                      onPanEnd: (_) => _end(),
                      onTapUp: (d) {
                        _start(d.localPosition);
                        _end();
                      },
                      child: Container(
                        decoration: BoxDecoration(
                          color: nn.card,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: nn.line),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Stack(fit: StackFit.expand, children: [
                          if (widget.background != null && File(widget.background!).existsSync())
                            Image.file(File(widget.background!), fit: BoxFit.fill),
                          if (widget.background == null) CustomPaint(painter: _DotGrid(nn.line)),
                          CustomPaint(painter: SketchPainter(_strokes, (col) => strokeColor(context, col), current: _current)),
                        ]),
                      ),
                    );
                  }),
                ),
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: nn.line))),
            child: Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, runSpacing: 8, children: [
              colorDot('ink'),
              colorDot('red'),
              colorDot('gray'),
              const SizedBox(width: 12),
              widthDot(2),
              widthDot(4),
              widthDot(8),
              const SizedBox(width: 12),
              IconButton(
                key: const ValueKey('sketch-eraser'),
                tooltip: 'Gomme',
                isSelected: _eraser,
                onPressed: () => setState(() => _eraser = !_eraser),
                icon: Icon(Icons.auto_fix_normal_outlined, color: _eraser ? NColors.red : nn.fg),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
