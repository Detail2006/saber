import 'package:saber/components/circuit_mode/circuit_models.dart';

/// The schematic of a 741 op-amp, with its nodes numbered.
CircuitDocument build741() {
  var document = CircuitDocument(scale: 0.5);

  void part(
    CircuitComponentType type,
    String id,
    int x,
    int y, {
    bool isMirrored = false,
    int quarterTurns = 0,
    String note = '',
  }) {
    document = document.add(type, (x: x, y: y));
    final added = document.components.last;
    document = document
        .update(
          added.copyWith(
            isMirrored: isMirrored,
            quarterTurns: quarterTurns,
            note: note,
          ),
        )
        .rename(added.id, id)!;
  }

  void resistor(String id, int x, int top, double value, String unit) {
    document = document
        .addBetween(.resistor, (x: x, y: top), (x: x, y: top + 4))
        .rename(document.nextId(.resistor), id)!;
    document = document.update(
      document.componentById(id)!.copyWith(value: value, unit: unit),
    );
  }

  void wire(List<int> points) => document = document.addWire([
    for (var i = 0; i < points.length; i += 2) (x: points[i], y: points[i + 1]),
  ]);

  part(.port, 'IN1', 25, 25, note: '1');
  part(.port, 'IN2', 49, 25, quarterTurns: 2, note: '2');
  part(.port, 'OUT', 94, 27, quarterTurns: 2, note: 'Vo');

  part(.pnp, 'Q12', 8, 10, isMirrored: true);
  part(.pnp, 'Q13B', 58, 10, note: '0.75X');
  part(.pnp, 'Q13A', 72, 10, note: '0.25X');
  part(.pnp, 'Q9', 20, 17, isMirrored: true);
  part(.pnp, 'Q8', 36, 17);
  part(.npn, 'Q1', 29, 25);
  part(.npn, 'Q2', 45, 25, isMirrored: true);
  part(.pnp, 'Q3', 31, 31, isMirrored: true);
  part(.pnp, 'Q4', 43, 31);
  part(.npn, 'Q11', 8, 43, isMirrored: true);
  part(.npn, 'Q10', 18, 43);
  part(.npn, 'Q7', 36, 41);
  part(.npn, 'Q5', 31, 47, isMirrored: true);
  part(.npn, 'Q6', 43, 47);
  part(.npn, 'Q16', 52, 38);
  part(.npn, 'Q17', 58, 42);
  part(.npn, 'Q22', 48, 54, isMirrored: true);
  part(.npn, 'Q19', 68, 22);
  part(.npn, 'Q18', 72, 28);
  part(.pnp, 'Q23', 72, 38);
  part(.npn, 'Q14', 88, 16, note: '3X');
  part(.npn, 'Q15', 82, 21, isMirrored: true);
  part(.pnp, 'Q21', 82, 33, isMirrored: true);
  part(.pnp, 'Q20', 88, 38, note: '3X');
  part(.npn, 'Q24', 82, 54, isMirrored: true);

  resistor('R5', 7, 20, 39, 'kΩ');
  resistor('R4', 19, 48, 5, 'kΩ');
  resistor('R1', 30, 51, 1, 'kΩ');
  resistor('R3', 37, 51, 50, 'kΩ');
  resistor('R2', 44, 51, 1, 'kΩ');
  resistor('R9', 53, 46, 50, 'kΩ');
  resistor('R8', 59, 46, 100, 'Ω');
  resistor('R10', 69, 30, 40, 'kΩ');
  resistor('R6', 89, 22, 27, 'Ω');
  resistor('R7', 89, 28, 27, 'Ω');
  resistor('R11', 87, 54, 50, 'kΩ');

  document = document.update(
    document.componentById('R10')!.copyWith(isMirrored: true),
  );

  part(.capacitor, 'Cc', 53, 31);
  document = document.update(
    document.componentById('Cc')!.copyWith(value: 30, unit: 'pF'),
  );

  for (final (i, (x, y)) in const [
    (7, 7),
    (59, 7),
    (73, 7),
    (89, 7),
    (19, 14),
    (37, 14),
    (37, 38),
    (53, 35), //
  ].indexed)
    part(.positiveSupply, 'P$i', x, y);
  for (final (i, (x, y)) in const [
    (7, 57), (19, 53), (30, 56), (37, 56), (44, 56), (47, 57), (53, 51), //
    (59, 51), (73, 41), (89, 41), (81, 57), (87, 59),
  ].indexed)
    part(.negativeSupply, 'N$i', x, y);
  // Only the first of each supply shows its voltage
  for (final component in document.components)
    if (component.type.isSupply && !component.id.endsWith('0'))
      document = document.update(component.copyWith(isLabelHidden: true));

  [
    // Bias
    [10, 10, 70, 10], [12, 10, 12, 13, 7, 13], [7, 12, 7, 20], //
    [7, 24, 7, 41], [10, 43, 16, 43], [12, 43, 12, 40, 7, 40],
    [7, 45, 7, 56], [19, 45, 19, 48], [22, 17, 34, 17],
    [37, 19, 37, 21], [31, 17, 31, 20, 37, 20],
    // Input stage
    [30, 23, 30, 21, 44, 21, 44, 23], [26, 25, 27, 25], [47, 25, 48, 25],
    [30, 27, 30, 29], [44, 27, 44, 29], [33, 31, 41, 31],
    [19, 19, 19, 41], [37, 31, 37, 35, 19, 35],
    [30, 33, 30, 45], [30, 41, 34, 41], [44, 33, 44, 45],
    [33, 47, 41, 47], [37, 43, 37, 47], [37, 47, 37, 51],
    [30, 49, 30, 51], [44, 49, 44, 51],
    // Gain stage
    [44, 38, 50, 38], [47, 38, 47, 31, 51, 31], [47, 38, 47, 52],
    [59, 12, 59, 40], [55, 31, 59, 31], [53, 40, 53, 46], [53, 42, 56, 42],
    [59, 44, 59, 46], [59, 38, 70, 38],
    // Output stage
    [73, 12, 73, 26],
    [69, 20, 69, 18, 73, 18],
    [66, 22, 65, 22, 65, 18, 69, 18],
    [69, 24, 69, 30], [69, 28, 70, 28], [69, 34, 77, 34, 77, 38, 86, 38],
    [73, 30, 73, 34], [73, 34, 73, 36], [73, 16, 86, 16], [89, 14, 89, 8],
    [81, 16, 81, 19], [89, 18, 89, 22], [84, 21, 89, 21], [89, 26, 89, 28],
    [89, 27, 93, 27], [81, 23, 81, 31], [81, 27, 89, 27], [89, 32, 89, 36],
    [84, 33, 89, 33], [81, 35, 81, 52], [50, 54, 87, 54],
    [81, 50, 87, 50, 87, 54],
  ].forEach(wire);

  for (final (text, x, y) in const [
    ('6', 13, 10),
    ('5', 7, 40),
    ('4', 37, 21),
    ('3', 37, 31),
    ('12', 30, 28), //
    ('13', 44, 28), ('24', 19, 46), ('7', 30, 41), ('9', 37, 47),
    ('10', 30, 50), ('11', 44, 50), ('8', 45, 38), ('14', 53, 42),
    ('15', 59, 45), ('16', 59, 38), ('17', 73, 16), ('18', 69, 28),
    ('19', 73, 34), ('23', 89, 21), ('21', 89, 33), ('20', 81, 50),
  ]) {
    document = document.addLabel((x: x, y: y));
    document = document.setLabel(document.labels.last.id, text);
  }
  return document;
}
