import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:saber/components/circuit_mode/circuit_models.dart';
import 'package:saber/data/ai/page_notes.dart';

/// What an AI gets to see of a page.
class const PageImage(
  /// A picture of the page. A circuit is only a box with names in here, since
  /// it's easy to misread how the parts are connected.
  final Uint8List png, {

  /// The circuit on the page as a SPICE netlist, or an empty string.
  final String netlist = '',
}) {
  static String netlistOf(CircuitDocument circuit) =>
      circuit.components.isEmpty
      ? ''
      : circuit.toSpiceNetlist(isForAi: true).trim();

  /// Identifies what the page looks like. This changes with the circuit, even
  /// if the same parts are only connected in another way.
  String get hash {
    final pngHash = PageNotesStore.hashImage(png);
    if (netlist.isEmpty) return pngHash;
    return sha256.convert(utf8.encode('$pngHash\n$netlist')).toString();
  }

  /// Tells the AI how to use the [netlist], or an empty string.
  String get circuitPrompt => netlist.isEmpty
      ? ''
      : '''
The page has a circuit that was drawn with a schematic editor. This is its exact SPICE netlist:

$netlistBlock

- Use only this netlist for what the circuit's parts, values and connections are. Node 0 is ground.
- In the picture, the circuit is a box with the names of its parts and nodes at their places. Use it only to see which part or node the handwriting is about. It has no wires in it, so never guess connections from it.
- For a transistor, the order is collector, base, emitter, or drain, gate, source, body. The transistor and diode models are placeholders.
- The comments have parts without a SPICE line, such as op-amps and dependent sources. They're part of the circuit too.
''';

  /// The [netlist] in Markdown.
  String get netlistBlock => '```spice\n$netlist\n```';
}
