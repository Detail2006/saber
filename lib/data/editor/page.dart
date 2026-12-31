import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' show FragmentShader;

import 'package:collection/collection.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_asset_cache.dart';
import 'package:saber/components/canvas/_circle_stroke.dart';
import 'package:saber/components/canvas/_rectangle_stroke.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/components/canvas/inner_canvas.dart';
import 'package:saber/components/canvas/pencil_shader.dart';
import 'package:saber/components/circuit_mode/circuit_models.dart';
import 'package:saber/components/circuit_mode/circuit_painter.dart';
import 'package:saber/components/circuit_mode/circuit_router.dart';
import 'package:saber/data/editor/editor_exporter.dart';
import 'package:saber/data/tools/laser_pointer.dart';
import 'package:sbn/has_size.dart';

typedef CanvasKey = GlobalKey<State<InnerCanvas>>;

class EditorPage extends ChangeNotifier implements HasSize {
  static const double defaultWidth = 1000;
  static const double defaultHeight = defaultWidth * 1.4;
  static const defaultSize = Size(defaultWidth, defaultHeight);
  static const _defaultArea = defaultWidth * defaultHeight;

  /// Adjusts the given dimensions to have roughly the same area as [defaultSize].
  static Size normalizePageSize(double width, double height) {
    final prospectiveArea = width * height;
    if (prospectiveArea <= 0 || !prospectiveArea.isFinite) return defaultSize;

    final sf = sqrt(_defaultArea / prospectiveArea);
    return Size(width * sf, height * sf);
  }

  /// The size of a whiteboard: about 30 tablet screens across, so it feels
  /// endless without needing to grow while you're drawing.
  static const boardSize = Size(40000, 40000);

  /// Where a whiteboard starts, near the middle of [boardSize].
  static const boardOrigin = Offset(19500, 19000);

  /// Whether this is a whiteboard, which is far too big to fit to the screen
  /// or to take a picture of. See [croppedToContent].
  bool get isBoard => size == boardSize;

  /// The part of a whiteboard that's near the screen, in page coordinates.
  /// This is only used to avoid drawing the whole background pattern.
  Rect? visibleRect;

  /// Where the typed text goes, or null if it fills the page.
  Rect? get textArea =>
      _textArea ?? (isBoard ? boardOrigin & const Size(1000, 14000) : null);
  final Rect? _textArea;

  @override
  final Size size;

  /// The circuit that's drawn on this page.
  CircuitDocument get circuit => _circuit;
  set circuit(CircuitDocument circuit) {
    _circuit = circuit;
    _circuitLayout = null;
  }

  CircuitDocument _circuit;

  /// Where the wires of the [circuit] go.
  CircuitLayout get circuitLayout =>
      _circuitLayout ??= CircuitLayout.route(circuit);
  CircuitLayout? _circuitLayout;

  Rect? get _circuitBounds =>
      CircuitGeometry.boundsOfCircuit(circuit, circuitLayout);

  /// A circuit that couldn't be read, e.g. because it's from a newer version.
  /// It's saved again as it was, unless there's a new [circuit].
  final String? _unreadableCircuit;

  late final CanvasKey innerCanvasKey = CanvasKey();
  RenderBox? _renderBox;
  RenderBox? get renderBox {
    return _renderBox ??=
        innerCanvasKey.currentState?.context.findRenderObject() as RenderBox?;
  }

  var _isRendered = false;
  bool get isRendered => _isRendered;
  set isRendered(bool isRendered) {
    if (isRendered == _isRendered) return;
    _isRendered = isRendered;

    // reset renderBox as renderObject has changed
    _renderBox = null;
  }

  FragmentShader get pencilShader => _pencilShader ??= PencilShader.create();
  FragmentShader? _pencilShader;

  final List<Stroke> strokes;
  final List<LaserStroke> laserStrokes;
  final List<EditorImage> images;
  final QuillStruct quill;

  EditorImage? backgroundImage;

  bool get isEmpty =>
      strokes.isEmpty &&
      images.isEmpty &&
      quill.controller.document.isEmpty() &&
      backgroundImage == null &&
      circuit.isEmpty &&
      _unreadableCircuit == null;
  bool get isNotEmpty => !isEmpty;

  /// The height of the canvas cropped to the content.
  double previewHeight({required int lineHeight}) {
    // avoid dividing by zero (this should never happen)
    assert(size.height != 0);
    assert(size.width != 0);
    if (size.height == 0 || size.width == 0) {
      return 0;
    }

    // if we have a background image, show full height
    if (backgroundImage != null) {
      return size.height;
    }

    /// The maximum y value of any stroke, image, or text.
    double maxY = 0;
    for (final stroke in strokes) {
      maxY = max(maxY, stroke.maxY);
    }
    for (final image in images) {
      maxY = max(maxY, image.dstRect.bottom);
    }
    maxY = max(maxY, _circuitBounds?.bottom ?? 0);
    if (!quill.controller.document.isEmpty()) {
      // this does not account for text that wraps to the next line
      final int linesOfText = quill.controller.document
          .toPlainText()
          .split('\n')
          .length;
      maxY = max(maxY, linesOfText * lineHeight * 1.5); // ×1.5 fudge factor
    }

    /// The uncropped height of the page.
    /// In lots of cases, this is [Editor.defaultHeight].
    final fullHeight = size.height;

    /// The height of the canvas (cropped),
    /// adjusted to be between 10% and 100% of the full height.
    final croppedHeight = min(fullHeight, max(maxY, 0) + (0.1 * fullHeight));

    return croppedHeight;
  }

  new({
    Size? size,
    double? width,
    double? height,
    List<Stroke>? strokes,
    List<EditorImage>? images,
    QuillStruct? quill,
    this.backgroundImage,
    this._textArea,
    CircuitDocument? circuit,
    this._unreadableCircuit,
  }) : assert(
         (size == null) || (width == null && height == null),
         "size and width/height shouldn't both be specified",
       ),
       size = size ?? Size(width ?? defaultWidth, height ?? defaultHeight),
       _circuit = circuit ?? CircuitDocument(),
       strokes = strokes ?? [],
       laserStrokes = [],
       images = images ?? [],
       quill =
           quill ??
           QuillStruct(
             controller: QuillController.basic(),
             focusNode: FocusNode(debugLabel: 'Quill Focus Node'),
           );

  factory fromJson(
    Map<String, dynamic> json, {
    required List<Uint8List>? inlineAssets,
    required bool readOnly,
    required int fileVersion,
    required String sbnPath,
    required AssetCache assetCache,
  }) {
    final size = Size(json['w'] ?? defaultWidth, json['h'] ?? defaultHeight);
    final circuitSource = json['c'] as String?;
    final circuit = circuitSource == null ? null : _parseCircuit(circuitSource);
    return EditorPage(
      size: size,
      strokes: parseStrokesJson(
        json['s'] as List?,
        page: HasSize(size),
        onlyFirstPage: false,
        fileVersion: fileVersion,
      ),
      images: parseImagesJson(
        json['i'] as List?,
        inlineAssets: inlineAssets,
        isThumbnail: readOnly,
        onlyFirstPage: false,
        sbnPath: sbnPath,
        assetCache: assetCache,
      ),
      quill: QuillStruct(
        controller: json['q'] != null
            ? QuillController(
                document: Document.fromJson(json['q'] as List),
                selection: const TextSelection.collapsed(offset: 0),
              )
            : QuillController.basic(),
        focusNode: FocusNode(debugLabel: 'Quill Focus Node'),
      ),
      backgroundImage: json['b'] != null
          ? parseImageJson(
              json['b'],
              inlineAssets: inlineAssets,
              isThumbnail: false,
              sbnPath: sbnPath,
              assetCache: assetCache,
            )
          : null,
      circuit: circuit,
      unreadableCircuit: circuit == null ? circuitSource : null,
    );
  }

  Map<String, dynamic> toJson(OrderedAssetCache assets) => {
    'w': size.width,
    'h': size.height,
    if (strokes.isNotEmpty)
      's': strokes.map((stroke) => stroke.toJson()).toList(),
    if (images.isNotEmpty)
      'i': images.map((image) => image.toJson(assets)).toList(),
    if (!quill.controller.document.isEmpty())
      'q': quill.controller.document.toDelta().toJson(),
    if (backgroundImage != null) 'b': backgroundImage?.toJson(assets),
    if (circuit.isEmpty)
      'c': ?_unreadableCircuit
    else
      'c': jsonEncode(circuit.toJson()),
  };

  static final _log = Logger('EditorPage');

  static CircuitDocument? _parseCircuit(String source) {
    try {
      return CircuitDocument.fromJson(
        jsonDecode(source) as Map<String, dynamic>,
      );
    } catch (e, st) {
      _log.warning('Could not read a circuit', e, st);
      return null;
    }
  }

  /// Compares two strokes by pen type, then highlighter color.
  static int compareStrokes(Stroke a, Stroke b) {
    final penTypeComparison = a.toolId.id.compareTo(b.toolId.id);
    if (penTypeComparison != 0) return penTypeComparison;
    if (a.toolId != .highlighter) return 0;
    return a.color.toARGB32().compareTo(b.color.toARGB32());
  }

  /// Inserts a stroke, while keeping the strokes sorted by
  /// [compareStrokes].
  void insertStroke(Stroke newStroke) {
    int index = 0;
    for (final stroke in strokes) {
      if (compareStrokes(stroke, newStroke) > 0) {
        break; // this stroke comes after the new stroke
      }
      index++;
    }
    strokes.insert(index, newStroke);
  }

  /// Sorts the strokes by [compareStrokes].
  void sortStrokes() => strokes.sort(compareStrokes);

  static List<Stroke> parseStrokesJson(
    List<dynamic>? strokes, {
    required HasSize page,
    required bool onlyFirstPage,
    required int fileVersion,
  }) => (strokes ?? [])
      .map((dynamic stroke) {
        final map = stroke as Map<String, dynamic>;
        final pageIndex = map['i'] ?? 0;
        if (onlyFirstPage && pageIndex > 0) return null;
        return Stroke.fromJson(
          map,
          fileVersion: fileVersion,
          pageIndex: pageIndex,
          page: page,
        );
      })
      .where((element) => element != null)
      .cast<Stroke>()
      .toList();

  static List<EditorImage> parseImagesJson(
    List<dynamic>? images, {
    required List<Uint8List>? inlineAssets,
    required bool isThumbnail,
    required bool onlyFirstPage,
    required String sbnPath,
    required AssetCache assetCache,
  }) =>
      images
          ?.cast<Map<String, dynamic>>()
          .map((Map<String, dynamic> image) {
            if (onlyFirstPage && image['i'] > 0) return null;
            return parseImageJson(
              image,
              inlineAssets: inlineAssets,
              isThumbnail: isThumbnail,
              sbnPath: sbnPath,
              assetCache: assetCache,
            );
          })
          .where((element) => element != null)
          .cast<EditorImage>()
          .toList() ??
      [];

  static EditorImage parseImageJson(
    Map<String, dynamic> json, {
    required List<Uint8List>? inlineAssets,
    required bool isThumbnail,
    required String sbnPath,
    required AssetCache assetCache,
  }) => EditorImage.fromJson(
    json,
    inlineAssets: inlineAssets,
    isThumbnail: isThumbnail,
    sbnPath: sbnPath,
    assetCache: assetCache,
  );

  /// Triggers a redraw of the strokes. If you need to redraw images,
  /// call [setState] instead.
  void redrawStrokes() {
    notifyListeners();
  }

  /// Updates the `pageIndex` fields of this page's strokes/images.
  void updatePageIndex(int pageIndex) {
    for (final stroke in strokes) stroke.pageIndex = pageIndex;
    for (final stroke in laserStrokes) stroke.pageIndex = pageIndex;
    for (final image in images) image.pageIndex = pageIndex;
    backgroundImage?.pageIndex = pageIndex;
  }

  @override
  void dispose() {
    quill.dispose();
    _pencilShader?.dispose();
    isRendered = false;
    for (final image in images) {
      image.dispose();
    }
    backgroundImage?.dispose();
    super.dispose();
  }

  /// [cloneForRasterization] creates some new resources that need to be
  /// disposed, but it also contains some resources from the original page
  /// that should not be disposed since they are still in use.
  ///
  /// Call this method instead of [dispose] to dispose only the resources
  /// exclusive to the cloned page.
  void disposeClonedData() {
    quill.dispose();
    _pencilShader?.dispose();
    isRendered = false;
    super.dispose();
  }

  EditorPage copyWith({
    Size? size,
    List<Stroke>? strokes,
    List<EditorImage>? images,
    QuillStruct? quill,
    EditorImage? backgroundImage,
    Rect? textArea,
    CircuitDocument? circuit,
  }) => EditorPage(
    size: size ?? this.size,
    strokes: strokes ?? this.strokes,
    images: images ?? this.images,
    quill: quill ?? this.quill,
    backgroundImage: backgroundImage ?? this.backgroundImage,
    textArea: textArea ?? _textArea,
    circuit: circuit ?? _circuit,
    unreadableCircuit: _unreadableCircuit,
  );

  /// Puts everything on [pages] onto one whiteboard, one below the other.
  ///
  /// The strokes and images are moved, not copied, so [pages] shouldn't be used
  /// afterwards.
  factory boardFrom(List<EditorPage> pages) {
    if (pages.isNotEmpty &&
        pages.first.isBoard &&
        pages.skip(1).every((page) => page.isEmpty)) {
      return pages.first;
    }

    final strokes = <Stroke>[];
    final images = <EditorImage>[];
    var offset = boardOrigin;
    for (final page in pages) {
      final pageOffset = page.isBoard ? Offset.zero : offset;

      final background = page.backgroundImage;
      if (background != null) {
        final fitted = applyBoxFit(
          background.backgroundFit,
          background.naturalSize.isEmpty ? page.size : background.naturalSize,
          page.size,
        ).destination;
        background.dstRect = Alignment.center
            .inscribe(fitted, Offset.zero & page.size)
            .shift(pageOffset);
        images.add(background);
      }
      for (final image in page.images)
        images.add(image..dstRect = image.dstRect.shift(pageOffset));
      for (final stroke in page.strokes)
        strokes.add(
          stroke
            ..shift(pageOffset)
            ..page = const HasSize(boardSize),
        );

      if (!page.isBoard) offset += Offset(0, page.size.height + 16);
    }

    final withText = pages
        .where((page) => !page.quill.controller.document.isEmpty())
        .toList();
    final QuillStruct? quill;
    if (withText.length > 1) {
      quill = QuillStruct(
        controller: QuillController(
          document: Document.fromDelta(
            withText
                .map((page) => page.quill.controller.document.toDelta())
                .reduce((all, next) => all.concat(next)),
          ),
          selection: const TextSelection.collapsed(offset: 0),
        ),
        focusNode: FocusNode(debugLabel: 'Quill Focus Node'),
      );
    } else {
      quill = withText.firstOrNull?.quill;
    }

    return EditorPage(
        size: boardSize,
        strokes: strokes,
        images: images,
        quill: quill,
        // Only a whiteboard can have a circuit already, and it's a single page
        circuit: pages
            .firstWhereOrNull((page) => page.isBoard && !page.circuit.isEmpty)
            ?.circuit,
      )
      ..updatePageIndex(0)
      ..sortStrokes();
  }

  /// The smallest rectangle around everything on this page,
  /// or null if there's nothing on it.
  Rect? get contentBounds {
    Rect? bounds;
    void include(Rect rect) {
      if (rect.isEmpty || !rect.isFinite) return;
      bounds = bounds?.expandToInclude(rect) ?? rect;
    }

    for (final stroke in strokes) {
      if (stroke.isEmpty) continue;
      include(switch (stroke) {
        CircleStroke(:final center, :final radius) => Rect.fromCircle(
          center: center,
          radius: radius + stroke.options.size,
        ),
        RectangleStroke(:final rect) => rect.inflate(stroke.options.size),
        _ => stroke.lowQualityPath.getBounds(),
      });
    }
    for (final image in images) include(image.dstRect);
    if (_circuitBounds case final circuitBounds?) include(circuitBounds);
    if (!quill.controller.document.isEmpty()) {
      final area = textArea ?? Offset.zero & size;
      // Assume that a line wraps after about 60 characters
      final lines = quill.controller.document
          .toPlainText()
          .split('\n')
          .fold(0, (total, line) => total + 1 + line.length ~/ 60);
      include(area.topLeft & Size(area.width, min(area.height, lines * 60.0)));
    }
    return bounds;
  }

  /// A copy of this whiteboard that's only as big as what's on it, so that it
  /// can be exported. Normal pages are returned as they are.
  EditorPage croppedToContent() {
    if (!isBoard) return this;

    var crop =
        contentBounds?.inflate(40) ??
        boardOrigin & const Size(defaultWidth, defaultHeight);
    // Circuits can only be moved by whole grid squares
    const gridSize = CircuitGeometry.gridSize;
    final gridLeft = (crop.left / gridSize).floor();
    final gridTop = (crop.top / gridSize).floor();
    crop = Rect.fromLTRB(
      gridLeft * gridSize,
      gridTop * gridSize,
      crop.right,
      crop.bottom,
    );
    return copyWith(
      size: crop.size,
      strokes: [
        for (final stroke in strokes)
          stroke.copy()
            ..shift(-crop.topLeft)
            ..page = HasSize(crop.size),
      ],
      images: [
        for (final image in images)
          image.copy()
            ..newImage = false
            ..dstRect = image.dstRect.shift(-crop.topLeft),
      ],
      textArea: textArea!.shift(-crop.topLeft),
      circuit: circuit.shift((x: -gridLeft, y: -gridTop)),
    );
  }

  /// Clones this page for use in a screenshot.
  ///
  /// Avoids bugs caused by the quill editor being attached to multiple
  /// contexts, and filters out strokes that shouldn't be rasterized.
  ///
  /// Make sure to call [disposeClonedData] on the returned page when
  /// you're done with it.
  EditorPage cloneForRasterization({bool rasterizeAllStrokes = false}) {
    return copyWith(
      strokes: rasterizeAllStrokes
          ? strokes
          : strokes.where(EditorExporter.shouldRasterizeStroke).toList(),
      quill: quill.cloneForScreenshot(),
    );
  }
}

class QuillStruct {
  final QuillController controller;
  late final FocusNode focusNode;
  StreamSubscription? changeSubscription;

  new({required this.controller, required this.focusNode});

  void dispose() {
    changeSubscription?.cancel();
    focusNode.dispose();
    controller.dispose();
  }

  QuillStruct cloneForScreenshot() => QuillStruct(
    controller: QuillController(
      document: Document.fromDelta(controller.document.toDelta()),
      selection: const TextSelection.collapsed(offset: 0),
    ),
    focusNode: FocusNode(debugLabel: 'Screenshot Quill Focus Node'),
  );
}
