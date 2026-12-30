import 'package:super_editor/super_editor.dart';

import 'fog_references.dart';

/// Marks `#tag` and `[[Drop]]` while a note is being written, so they read as
/// references without a separate reading mode.
///
/// Editor state only: [FogDocumentCodec] and the Markdown serializer skip
/// attributions they do not know, so this is never stored.
const fogLiveReferenceAttribution = NamedAttribution('fogdrop-live-reference');

/// Where [fogLiveReferenceAttribution] belongs in [node], as `[start, end)`.
/// It is the rule a saved Fog or Drop reads its tags and links by, so what is
/// marked is what is saved (#163).
List<(int, int)> liveReferenceRanges(TextNode node) => [
  for (final reference in FogReferences.inNode(node))
    (reference.start, reference.end),
];

List<(int, int)> _currentRanges(AttributedText text) => [
  for (final span in text.getAttributionSpans({fogLiveReferenceAttribution}))
    (span.start, span.end + 1),
]..sort((a, b) => a.$1.compareTo(b.$1));

bool _same(List<(int, int)> a, List<(int, int)> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Marks a document before an editor opens it. Nothing is recorded in history.
void markLiveReferences(Document document) {
  for (final node in document) {
    if (node is! TextNode) continue;
    final text = node.text;
    if (text.length == 0) continue;
    final wanted = liveReferenceRanges(node);
    if (_same(_currentRanges(text), wanted)) continue;
    text.removeAttribution(
      fogLiveReferenceAttribution,
      SpanRange(0, text.length - 1),
    );
    for (final (start, end) in wanted) {
      text.addAttribution(
        fogLiveReferenceAttribution,
        SpanRange(start, end - 1),
      );
    }
  }
}

/// Keeps the marks in step with each edit. It runs inside the edit's own
/// transaction, so one undo takes back the text and its marks together.
class FogLiveReferenceReaction extends EditReaction {
  const FogLiveReferenceReaction();

  @override
  void modifyContent(
    EditContext editorContext,
    RequestDispatcher requestDispatcher,
    List<EditEvent> changeList,
  ) {
    final ids = <String>{
      for (final event in List.of(changeList))
        if (event is DocumentEdit)
          if (event.change case final NodeDocumentChange change
              when change is! NodeRemovedEvent)
            change.nodeId,
    };
    final document = editorContext.document;
    final requests = <EditRequest>[];
    for (final id in ids) {
      final node = document.getNodeById(id);
      if (node is! TextNode || node.text.length == 0) continue;
      final wanted = liveReferenceRanges(node);
      if (_same(_currentRanges(node.text), wanted)) continue;
      DocumentRange range(int start, int end) => DocumentRange(
        start: DocumentPosition(
          nodeId: id,
          nodePosition: TextNodePosition(offset: start),
        ),
        end: DocumentPosition(
          nodeId: id,
          nodePosition: TextNodePosition(offset: end),
        ),
      );
      requests.add(
        RemoveTextAttributionsRequest(
          documentRange: range(0, node.text.length),
          attributions: {fogLiveReferenceAttribution},
        ),
      );
      for (final (start, end) in wanted) {
        requests.add(
          AddTextAttributionsRequest(
            documentRange: range(start, end),
            attributions: {fogLiveReferenceAttribution},
          ),
        );
      }
    }
    if (requests.isNotEmpty) requestDispatcher.execute(requests);
  }
}
