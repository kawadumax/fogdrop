import 'package:flutter/material.dart';
import 'package:super_editor/super_editor.dart';

import '../theme/design_tokens.dart';

/// Draws a fenced code block (```) as a filled, rounded box.
///
/// super_editor turns a fence into a [ParagraphNode] whose block type is
/// [codeAttribution], and renders it like any other paragraph. This builder
/// claims only those paragraphs and wraps the stock [ParagraphComponent], so
/// selection, the caret and hit-testing keep working through
/// [ProxyDocumentComponent]. Put it before the default builders.
class FogCodeBlockComponentBuilder extends ParagraphComponentBuilder {
  const FogCodeBlockComponentBuilder();

  static bool isCodeBlock(DocumentNode node) =>
      node is ParagraphNode &&
      node.getMetadataValue(NodeMetadata.blockType) == codeAttribution;

  @override
  SingleColumnLayoutComponentViewModel? createViewModel(
    Document document,
    DocumentNode node,
  ) => isCodeBlock(node) ? super.createViewModel(document, node) : null;

  @override
  Widget? createComponent(
    SingleColumnDocumentComponentContext componentContext,
    SingleColumnLayoutComponentViewModel componentViewModel,
  ) {
    if (componentViewModel is! ParagraphComponentViewModel ||
        componentViewModel.blockType != codeAttribution) {
      return null;
    }
    return FogCodeBlock(
      key: componentContext.componentKey,
      viewModel: componentViewModel,
    );
  }
}

/// The box around one code block. Colors, corner and padding come from the
/// design tokens (`AppColors.codeBackground`, `AppRadius.control`,
/// `AppSpace`).
class FogCodeBlock extends StatefulWidget {
  const FogCodeBlock({super.key, required this.viewModel});

  final ParagraphComponentViewModel viewModel;

  @override
  State<FogCodeBlock> createState() => _FogCodeBlockState();
}

class _FogCodeBlockState extends State<FogCodeBlock>
    with ProxyDocumentComponent<FogCodeBlock>, ProxyTextComposable {
  final _paragraphKey = GlobalKey();

  @override
  GlobalKey<State<StatefulWidget>> get childDocumentComponentKey =>
      _paragraphKey;

  @override
  TextComposable get childTextComposable =>
      childDocumentComponentKey.currentState as TextComposable;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      // The fill sits behind the text and takes no pointer events. A filled
      // box would otherwise answer hit tests itself and keep taps from
      // reaching the editor's gesture layer, so the caret could not be
      // placed inside a code block.
      Positioned.fill(
        child: IgnorePointer(
          child: DecoratedBox(
            key: const ValueKey('fog-code-block'),
            decoration: BoxDecoration(
              color: context.appColors.codeBackground,
              borderRadius: AppRadius.controlAll,
            ),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.md,
          vertical: AppSpace.sm,
        ),
        child: ParagraphComponent(
          key: _paragraphKey,
          viewModel: widget.viewModel,
        ),
      ),
    ],
  );
}
