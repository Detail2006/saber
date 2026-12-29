import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:image/image.dart' as im;
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pool/pool.dart';
import 'package:saber/data/ai/study_notes.dart';
import 'package:screenshot/screenshot.dart';

/// Turns study notes into a PDF.
///
/// PDFs can't show LaTeX by themselves, so each paragraph is drawn the way
/// it looks in the app and added as a picture.
abstract class StudyNotesPdf {
  static const _pageFormat = PdfPageFormat.letter;
  static const _margin = 48.0;
  static final _contentWidth = _pageFormat.width - _margin * 2;

  // Leaves room for the page number
  static final _contentHeight = _pageFormat.height - _margin * 2 - 24;

  static const _pixelRatio = 2.5;

  static Future<Uint8List> make(
    String markdown, {

    /// Adds the original handwriting to the end of the PDF.
    required Future<void> Function(pw.Document pdf) addHandwriting,
  }) async {
    // A few at a time, so that long lectures don't use up the memory
    final pool = Pool(4);
    final pictures = await Future.wait([
      for (final block in StudyNotes.splitBlocks(markdown))
        pool.withResource(() => _draw(block)),
    ]);

    final pdf = pw.Document();
    pdf.addPage(
      pw.MultiPage(
        pageFormat: _pageFormat,
        margin: const pw.EdgeInsets.all(_margin),
        // The default limit is 20 pages
        maxPages: 1000,
        footer: (context) => pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text(
            '${context.pageNumber}',
            style: const pw.TextStyle(fontSize: 9),
          ),
        ),
        build: (context) => [
          for (final (:jpg, :height) in pictures)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 8),
              child: pw.Image(
                pw.MemoryImage(jpg),
                width: _contentWidth,
                // Shrink anything that's taller than a page
                height: height.clamp(0, _contentHeight - 8).toDouble(),
                alignment: pw.Alignment.topLeft,
              ),
            ),
        ],
      ),
    );
    await addHandwriting(pdf);
    return pdf.save();
  }

  static Future<({Uint8List jpg, double height})> _draw(String block) async {
    final image = await ScreenshotController().longWidgetToUiImage(
      _Block(block, width: _contentWidth),
      constraints: BoxConstraints.tightFor(width: _contentWidth),
      pixelRatio: _pixelRatio,
      delay: const Duration(milliseconds: 20),
    );
    try {
      final width = image.width, height = image.height;
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final pixels = data!.buffer;
      final jpg = await _encodeJpg(pixels, width, height);
      return (jpg: jpg, height: height / _pixelRatio);
    } finally {
      image.dispose();
    }
  }

  /// This is separate from [_draw] so that the isolate isn't sent the image,
  /// which can't be copied.
  static Future<Uint8List> _encodeJpg(ByteBuffer rgba, int width, int height) =>
      Isolate.run(
        () => im.encodeJpg(
          im.Image.fromBytes(
            width: width,
            height: height,
            bytes: rgba,
            order: im.ChannelOrder.rgba,
          ),
          quality: 90,
        ),
      );
}

class const _Block(final String markdown, {required final double width})
    extends StatelessWidget {
  static final _theme = ThemeData(
    brightness: .light,
    colorScheme: const ColorScheme.light(),
  );

  @override
  Widget build(BuildContext context) {
    return MediaQuery(
      data: MediaQueryData(size: Size(width, 10000)),
      child: Localizations(
        locale: const Locale('en', 'US'),
        delegates: GlobalMaterialLocalizations.delegates,
        child: Theme(
          data: _theme,
          child: Material(
            color: Colors.white,
            child: SizedBox(
              width: width,
              child: GptMarkdown(
                markdown,
                style: const TextStyle(
                  color: Colors.black,
                  fontSize: 11,
                  height: 1.4,
                ),
                useDollarSignsForLatex: true,
                isStreaming: false,
                autolink: false,
                html: false,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
