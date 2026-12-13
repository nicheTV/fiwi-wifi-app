import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Lightweight, interactive perspective model of the GL.iNet GL-AR750.
class Router3DModel extends StatefulWidget {
  const Router3DModel({super.key});

  @override
  State<Router3DModel> createState() => _Router3DModelState();
}

class _Router3DModelState extends State<Router3DModel> {
  double _yaw = -0.55;
  double _pitch = 0.22;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 224,
      decoration: BoxDecoration(
        color: const Color(0xFF101923),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFF00E5A8).withOpacity(0.20)),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF172631), Color(0xFF0D141D)],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            top: 16,
            left: 18,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Text('YOUR FIWI ROUTER',
                    style: TextStyle(color: Color(0xFF00E5A8), fontSize: 9,
                        fontWeight: FontWeight.w800, letterSpacing: 1.5)),
                SizedBox(height: 4),
                Text('GL-AR750', style: TextStyle(color: Colors.white,
                    fontSize: 14, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
          Positioned.fill(
            top: 42,
            bottom: 24,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanUpdate: (details) {
                setState(() {
                  _yaw += details.delta.dx * 0.012;
                  _pitch = (_pitch - details.delta.dy * 0.008)
                      .clamp(-0.65, 0.75).toDouble();
                });
              },
              child: CustomPaint(
                painter: _RouterPainter(yaw: _yaw, pitch: _pitch),
              ),
            ),
          ),
          const Positioned(
            bottom: 12,
            left: 0,
            right: 0,
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.threed_rotation_rounded,
                      color: Colors.white38, size: 13),
                  SizedBox(width: 6),
                  Text('DRAG TO ROTATE',
                      style: TextStyle(color: Colors.white38, fontSize: 9,
                          letterSpacing: 1.2, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RouterPainter extends CustomPainter {
  final double yaw;
  final double pitch;
  const _RouterPainter({required this.yaw, required this.pitch});

  Offset _project(Offset3 p, Size size) {
    final cy = math.cos(yaw), sy = math.sin(yaw);
    final cp = math.cos(pitch), sp = math.sin(pitch);
    final x = p.x * cy - p.y * sy;
    final z0 = p.x * sy + p.y * cy;
    final y = p.z * cp - z0 * sp;
    final z = p.z * sp + z0 * cp + 5.2;
    final scale = 116 / z;
    return Offset(size.width / 2 + x * scale, size.height * 0.58 - y * scale);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final shadow = Paint()..color = Colors.black.withOpacity(0.42)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 13);
    canvas.drawOval(Rect.fromCenter(
      center: Offset(size.width / 2, size.height * 0.79),
      width: size.width * 0.53, height: 17), shadow);

    const v = <Offset3>[
      Offset3(-1.65, -0.92, -0.18), Offset3(1.65, -0.92, -0.18),
      Offset3(1.65, 0.92, -0.18), Offset3(-1.65, 0.92, -0.18),
      Offset3(-1.65, -0.92, 0.18), Offset3(1.65, -0.92, 0.18),
      Offset3(1.65, 0.92, 0.18), Offset3(-1.65, 0.92, 0.18),
    ];
    final faces = <_Face>[
      _Face([0, 1, 2, 3], const Color(0xFF111923), 0),
      _Face([0, 1, 5, 4], const Color(0xFF263440), 1),
      _Face([1, 2, 6, 5], const Color(0xFF1B2732), 2),
      _Face([3, 2, 6, 7], const Color(0xFF0B1118), 3),
      _Face([0, 3, 7, 4], const Color(0xFF17232D), 4),
      _Face([4, 5, 6, 7], const Color(0xFF354451), 5),
    ];
    final projected = v.map((p) => _project(p, size)).toList();
    final sorted = [...faces]..sort((a, b) {
      double depth(_Face f) => f.indices
          .map((i) => v[i].y * math.sin(yaw) + v[i].x * math.cos(yaw))
          .reduce((a, b) => a + b) / f.indices.length;
      return depth(a).compareTo(depth(b));
    });
    for (final face in sorted) {
      final path = Path()..moveTo(projected[face.indices[0]].dx,
          projected[face.indices[0]].dy);
      for (final i in face.indices.skip(1)) {
        path.lineTo(projected[i].dx, projected[i].dy);
      }
      path.close();
      canvas.drawPath(path, Paint()..color = face.color);
      canvas.drawPath(path, Paint()
        ..color = Colors.white.withOpacity(0.10)
        ..style = PaintingStyle.stroke..strokeWidth = 1);
    }

    // Two external antennas, attached along the rear edge.
    for (final x in [-1.25, 1.25]) {
      final base = _project(Offset3(x, 0.72, 0.18), size);
      final tip = _project(Offset3(x, 0.72, 1.55), size);
      final antennaPaint = Paint()
        ..color = const Color(0xFF101820)
        ..strokeWidth = 7
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(base, tip, antennaPaint);
      canvas.drawLine(base, tip, Paint()
        ..color = Colors.white.withOpacity(0.16)
        ..strokeWidth = 1.1..strokeCap = StrokeCap.round);
      canvas.drawCircle(base, 4.5, Paint()..color = const Color(0xFF53616B));
    }

    // Branding and status LEDs are kept subtle on the top surface.
    final logo = _project(Offset3(-0.72, -0.30, 0.19), size);
    final text = TextPainter(
      text: const TextSpan(text: 'GL.iNet',
        style: TextStyle(color: Color(0xFFB8C5CC), fontSize: 10,
            fontWeight: FontWeight.w700, letterSpacing: 0.4)),
      textDirection: TextDirection.ltr,
    )..layout();
    text.paint(canvas, logo);
    for (var i = 0; i < 4; i++) {
      final led = _project(Offset3(0.68 + i * 0.16, -0.42, 0.19), size);
      canvas.drawCircle(led, 1.8, Paint()
        ..color = i == 0 ? const Color(0xFF00E5A8) : const Color(0xFF75848D));
    }
  }

  @override
  bool shouldRepaint(covariant _RouterPainter oldDelegate) =>
      oldDelegate.yaw != yaw || oldDelegate.pitch != pitch;
}

class Offset3 {
  final double x, y, z;
  const Offset3(this.x, this.y, this.z);
}

class _Face {
  final List<int> indices;
  final Color color;
  final int id;
  const _Face(this.indices, this.color, this.id);
}
