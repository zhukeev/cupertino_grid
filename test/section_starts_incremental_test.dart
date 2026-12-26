import 'package:cupertino_grid/cupertino_grid.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// The section-start scan is memoized and, on a page append, extends over
/// the new tail only — but only when the key sync PROVES an append. A
/// count that grows because items were prepended must rescan: every
/// index moved, so every memoized start is stale.
void main() {
  Widget grid(List<int> items, {required List<int> calls}) => MaterialApp(
    home: Scaffold(
      body: CupertinoGrid(
        itemCount: items.length,
        columnCounts: const [5],
        columns: 5,
        minLabelColumns: 1,
        itemKey: (index) => items[index],
        itemsVersion: items,
        itemBuilder: (context, index, targetSize) => const ColoredBox(color: Color(0xFF808080)),
        sectionLabelFor: (index) {
          calls.add(index);
          return items[index] % 10 == 0 ? 'L${items[index]}' : null;
        },
        sectionLabelBuilder: (context, label) => Text(label),
      ),
    ),
  );

  testWidgets('a proven page append scans only the new tail', (tester) async {
    final calls = <int>[];
    var items = [for (var i = 0; i < 100; i++) i];
    await tester.pumpWidget(grid(items, calls: calls));
    await tester.pumpAndSettle();
    expect(calls.toSet(), containsAll([for (var i = 0; i < 100; i++) i]), reason: 'initial scan covers the list');

    calls.clear();
    items = [...items, for (var i = 100; i < 140; i++) i];
    await tester.pumpWidget(grid(items, calls: calls));
    await tester.pumpAndSettle();
    // The appended tail is scanned…
    expect(calls.toSet(), containsAll([for (var i = 100; i < 140; i++) i]));
    // …and the old prefix is not: below index 100 the callback only runs
    // for visible pills' label text (section starts), never a full scan.
    expect(calls.where((i) => i < 100 && items[i] % 10 != 0), isEmpty, reason: 'old prefix was rescanned');
  });

  testWidgets('items prepended (count grows) rescan every start', (tester) async {
    final calls = <int>[];
    var items = [for (var i = 1; i <= 100; i++) i];
    await tester.pumpWidget(grid(items, calls: calls));
    await tester.pumpAndSettle();
    expect(find.text('L10'), findsOneWidget);

    calls.clear();
    // Newer items land at the head: every old index shifts by 5, and the
    // first section now starts at index 0 (item 1000).
    items = [1000, 1001, 1002, 1003, 1004, ...items];
    await tester.pumpWidget(grid(items, calls: calls));
    await tester.pumpAndSettle();
    expect(
      calls.toSet(),
      containsAll([for (var i = 0; i < 105; i++) i]),
      reason: 'a prepend is not an append — full rescan',
    );
    expect(find.text('L1000'), findsOneWidget, reason: 'the new head section must get its pill');
  });
}
