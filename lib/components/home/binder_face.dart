import 'package:material_ui/material_ui.dart';
import 'package:saber/data/file_manager/folder_cover.dart';

/// The front of a binder, with its color, doodle and name.
class BinderFace extends StatelessWidget {
  const new({super.key, required this.name, required this.cover});

  final String name;
  final FolderCover cover;

  /// Width / height
  static const aspectRatio = 0.75;

  @override
  Widget build(BuildContext context) {
    final spineColor = Color.lerp(cover.color, Colors.black, 0.25)!;
    return AspectRatio(
      aspectRatio: aspectRatio,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          return ClipRRect(
            borderRadius: .horizontal(
              left: .circular(width * 0.03),
              right: .circular(width * 0.07),
            ),
            child: ColoredBox(
              color: cover.color,
              child: Stack(
                fit: .expand,
                children: [
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: width * 0.14,
                    child: ColoredBox(
                      color: spineColor,
                      child: Column(
                        mainAxisAlignment: .spaceEvenly,
                        children: [
                          for (var i = 0; i < 3; ++i)
                            Container(
                              width: width * 0.06,
                              height: width * 0.06,
                              decoration: const BoxDecoration(
                                color: Color(0xFFD9DCE0),
                                shape: .circle,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  CustomPaint(painter: CoverPainter(cover.strokes)),
                  Positioned(
                    left: width * 0.2,
                    right: width * 0.06,
                    top: width * 0.1,
                    child: Container(
                      padding: .symmetric(
                        horizontal: width * 0.03,
                        vertical: width * 0.025,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFDFBF5),
                        borderRadius: .circular(width * 0.02),
                      ),
                      child: Text(
                        name,
                        textAlign: .center,
                        maxLines: 2,
                        overflow: .ellipsis,
                        style: TextStyle(
                          color: const Color(0xFF22252A),
                          fontSize: width * 0.115,
                          height: 1.2,
                          fontWeight: .w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Draws the doodle on a binder.
class CoverPainter extends CustomPainter {
  const new(this.strokes);

  final List<CoverStroke> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width);
    for (final CoverStroke(:color, :width, :points) in strokes) {
      if (points.isEmpty) continue;
      final paint = Paint()..color = color;
      if (points.length == 1) {
        canvas.drawCircle(points.single, width / 2, paint);
        continue;
      }

      paint
        ..style = .stroke
        ..strokeWidth = width
        ..strokeCap = .round
        ..strokeJoin = .round;
      final path = Path()..moveTo(points.first.dx, points.first.dy);
      for (var i = 1; i < points.length - 1; ++i) {
        final point = points[i], middle = (point + points[i + 1]) / 2;
        path.quadraticBezierTo(point.dx, point.dy, middle.dx, middle.dy);
      }
      path.lineTo(points.last.dx, points.last.dy);
      canvas.drawPath(path, paint);
    }
  }

  // The strokes are edited in place while drawing
  @override
  bool shouldRepaint(CoverPainter oldDelegate) => true;
}
