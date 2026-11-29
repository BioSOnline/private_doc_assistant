import 'package:private_doc_assistant/src/core/retrieval/retriever.dart';

/// A numbered source shown to the model and, if cited, to the user.
class SourceRef {
  const SourceRef({
    required this.index,
    required this.chunkId,
    required this.docId,
    required this.docTitle,
    required this.fileName,
    required this.page,
    required this.pageLabel,
    required this.text,
  });

  /// 1-based number used in "[n]" citations.
  final int index;
  final int chunkId;
  final int docId;
  final String docTitle;
  final String fileName;

  /// Primary page of the chunk.
  final int page;
  final String pageLabel;
  final String text;
}

class BuiltPrompt {
  const BuiltPrompt(this.text, this.sources);

  final String text;
  final List<SourceRef> sources;
}

/// The exact sentence the model is told to use when it cannot answer.
const String kIdkModelPhrase = "I don't know.";

/// What the user sees when the assistant abstains.
const String kIdkUserMessage =
    "I don't know - your documents don't seem to cover that.";

/// Builds a grounded prompt: instructions, numbered sources, question.
///
/// Instructions go in the user turn rather than a system turn because
/// Gemma's chat template has no system role.
class PromptBuilder {
  const PromptBuilder({this.maxContextChars = 5200, this.maxChunkChars = 1400});

  /// Budget for all source text (~1.3k tokens), leaving room in a 4k
  /// context for the instructions and a ~400-token answer.
  final int maxContextChars;
  final int maxChunkChars;

  BuiltPrompt build(String question, List<RetrievedChunk> chunks) {
    final sources = <SourceRef>[];
    final buffer = StringBuffer()
      ..writeln('You answer questions using ONLY the numbered sources below.')
      ..writeln('Rules:')
      ..writeln('- Use only facts stated in the sources. No outside knowledge.')
      ..writeln('- Cite the source number after each fact, like [1] or [2].')
      ..writeln('- If the sources do not contain the answer, reply exactly: '
          '$kIdkModelPhrase')
      ..writeln('- Answer in at most 4 short sentences.')
      ..writeln()
      ..writeln('Sources:');
    var used = 0;
    for (final rc in chunks) {
      final remaining = maxContextChars - used;
      if (remaining < 200) {
        break;
      }
      var text = rc.chunk.text;
      final cap = remaining < maxChunkChars ? remaining : maxChunkChars;
      if (text.length > cap) {
        text = '${text.substring(0, cap)}...';
      }
      final ref = SourceRef(
        index: sources.length + 1,
        chunkId: rc.chunk.id,
        docId: rc.chunk.docId,
        docTitle: rc.chunk.docTitle,
        fileName: rc.chunk.fileName,
        page: rc.chunk.primaryPage,
        pageLabel: rc.chunk.pageLabel,
        text: rc.chunk.text,
      );
      sources.add(ref);
      used += text.length;
      buffer
        ..writeln('[${ref.index}] (${ref.fileName}, ${ref.pageLabel})')
        ..writeln(text)
        ..writeln();
    }
    buffer
      ..writeln('Question: ${question.trim()}')
      ..write('Answer:');
    return BuiltPrompt(buffer.toString(), sources);
  }
}
