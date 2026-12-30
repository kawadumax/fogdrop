import 'package:flutter/material.dart';
import 'package:super_editor/super_editor.dart';

import '../theme/design_tokens.dart';

/// The height a `---` rule takes in Fog and Drop text, line included. The
/// Timeline card and the editors use the same.
const fogRuleHeight = AppSpace.xl;

/// Draws a `---` rule in the divider colour with the Timeline card's
/// spacing. super_editor's own rule is grey and a little tighter.
class FogHorizontalRuleComponentBuilder extends HorizontalRuleComponentBuilder {
  const FogHorizontalRuleComponentBuilder();

  @override
  Widget? createComponent(
    SingleColumnDocumentComponentContext componentContext,
    SingleColumnLayoutComponentViewModel componentViewModel,
  ) {
    if (componentViewModel is! HorizontalRuleComponentViewModel) return null;
    return Builder(
      builder: (context) => Padding(
        // super_editor's rule is a 16px tall Divider; xs above and below
        // makes it fogRuleHeight, like the card's.
        padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
        child: HorizontalRuleComponent(
          componentKey: componentContext.componentKey,
          color: context.appColors.divider,
          selection:
              componentViewModel.selection?.nodeSelection
                  as UpstreamDownstreamNodeSelection?,
          selectionColor: componentViewModel.selectionColor,
          showCaret: componentViewModel.caret != null,
          caretColor: componentViewModel.caretColor,
          opacity: componentViewModel.opacity,
        ),
      ),
    );
  }
}
