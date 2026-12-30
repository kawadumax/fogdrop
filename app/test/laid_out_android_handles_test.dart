import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fogdrop/editor/laid_out_android_handles.dart';
import 'package:super_editor/super_editor.dart';

/// A layout that has components only for [laidOut] node ids.
class _Layout implements DocumentLayout {
  _Layout(this.laidOut);
  final Set<String> laidOut;

  @override
  DocumentComponent? getComponentByNodeId(String nodeId) =>
      laidOut.contains(nodeId) ? _Component() : null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Component extends State<StatefulWidget> with DocumentComponent {
  @override
  Widget build(BuildContext context) => throw UnimplementedError();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

DocumentSelection _select(String base, String extent) => DocumentSelection(
  base: DocumentPosition(
    nodeId: base,
    nodePosition: const TextNodePosition(offset: 0),
  ),
  extent: DocumentPosition(
    nodeId: extent,
    nodePosition: const TextNodePosition(offset: 0),
  ),
);

void main() {
  // The full case (#164) is covered by the 1280 px capture test in
  // fog_capture_test.dart, which pastes into the inline composer.
  test('hides a selection until both of its blocks are laid out', () {
    final source = ValueNotifier<DocumentSelection?>(null);
    addTearDown(source.dispose);
    final layout = _Layout({'a'});
    final selection = LaidOutSelection(source, layout);

    expect(selection.value, isNull);

    source.value = _select('a', 'a');
    expect(selection.value, source.value);

    source.value = _select('a', 'b');
    expect(selection.value, isNull);
    source.value = _select('b', 'a');
    expect(selection.value, isNull);

    layout.laidOut.add('b');
    expect(selection.value, source.value);
  });

  test('passes listeners through and compares by source', () {
    final source = ValueNotifier<DocumentSelection?>(null);
    addTearDown(source.dispose);
    final layout = _Layout({'a'});
    final selection = LaidOutSelection(source, layout);
    var calls = 0;
    void listener() => calls++;

    selection.addListener(listener);
    source.value = _select('a', 'a');
    expect(calls, 1);
    selection.removeListener(listener);
    source.value = null;
    expect(calls, 1);

    expect(selection, LaidOutSelection(source, layout));
    expect(selection.hashCode, LaidOutSelection(source, layout).hashCode);
    expect(selection == LaidOutSelection(source, _Layout({'a'})), isFalse);
  });
}
