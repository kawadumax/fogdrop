import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:super_editor/super_editor.dart';

/// The Android caret and handles layer, kept from reading a selection whose
/// block isn't laid out yet (#164).
///
/// super_editor tries to build its layers only after the content's layout,
/// but in some frame timings the layer still rebuilds first. Pasting into the
/// inline composer on a wide screen did this: the caret moved into the new
/// block before the block had a component, and the layer's caret lookup hit a
/// null check. Until both ends of the selection are laid out, the layer sees
/// no selection; the content's layout pass rebuilds the layer right after,
/// with the real one.
class LaidOutAndroidHandlesLayerBuilder
    extends SuperEditorAndroidHandlesDocumentLayerBuilder {
  const LaidOutAndroidHandlesLayerBuilder({super.caretColor, super.caretWidth});

  @override
  ContentLayerWidget build(
    BuildContext context,
    SuperEditorContext editContext,
  ) {
    final layer = super.build(context, editContext);
    if (layer is! AndroidHandlesDocumentLayer) return layer;
    return AndroidHandlesDocumentLayer(
      key: layer.key,
      document: layer.document,
      documentLayout: layer.documentLayout,
      selection: LaidOutSelection(layer.selection, layer.documentLayout),
      changeSelection: layer.changeSelection,
      caretWidth: layer.caretWidth,
      caretColor: layer.caretColor,
      showDebugPaint: layer.showDebugPaint,
    );
  }
}

/// [selection], or null while one of its ends is in a block that
/// [layout] has no component for yet.
@visibleForTesting
class LaidOutSelection implements ValueListenable<DocumentSelection?> {
  LaidOutSelection(this.selection, this.layout);

  final ValueListenable<DocumentSelection?> selection;
  final DocumentLayout layout;

  @override
  DocumentSelection? get value {
    final current = selection.value;
    if (current == null) return null;
    final laidOut =
        layout.getComponentByNodeId(current.base.nodeId) != null &&
        layout.getComponentByNodeId(current.extent.nodeId) != null;
    return laidOut ? current : null;
  }

  @override
  void addListener(VoidCallback listener) => selection.addListener(listener);

  @override
  void removeListener(VoidCallback listener) =>
      selection.removeListener(listener);

  // Equal for the same source, so the layer doesn't swap listeners on
  // every rebuild.
  @override
  bool operator ==(Object other) =>
      other is LaidOutSelection &&
      identical(other.selection, selection) &&
      identical(other.layout, layout);

  @override
  int get hashCode =>
      Object.hash(identityHashCode(selection), identityHashCode(layout));
}
