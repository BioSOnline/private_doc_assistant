/// The models the app can download. Nothing is bundled in the app binary.
///
/// URLs are pinned to a Hugging Face commit so the SHA-256 below stays valid
/// even if the repository is updated. The hashes are the Git LFS object ids
/// reported by `https://huggingface.co/api/models/<repo>?blobs=true`
/// (see README, "Verifying model checksums").
library;

enum ModelRole { llm, embedder }

class ModelSpec {
  const ModelSpec({
    required this.id,
    required this.displayName,
    required this.role,
    required this.fileName,
    required this.url,
    required this.sizeBytes,
    required this.sha256,
    required this.license,
    this.notes = '',
  });

  final String id;
  final String displayName;
  final ModelRole role;
  final String fileName;
  final String url;
  final int sizeBytes;

  /// Lower-case hex SHA-256 of the complete file.
  final String sha256;
  final String license;
  final String notes;

  double get sizeMb => sizeBytes / (1024 * 1024);
}

class ModelCatalog {
  const ModelCatalog._();

  static const ModelSpec gemma3 = ModelSpec(
    id: 'gemma-3-1b-it-q4_k_m',
    displayName: 'Gemma 3 1B Instruct (Q4_K_M)',
    role: ModelRole.llm,
    fileName: 'gemma-3-1b-it-Q4_K_M.gguf',
    url: 'https://huggingface.co/ggml-org/gemma-3-1b-it-GGUF/resolve/'
        'f9c28bcd85737ffc5aef028638d3341d49869c27/gemma-3-1b-it-Q4_K_M.gguf',
    sizeBytes: 806058240,
    sha256: '8ccc5cd1f1b3602548715ae25a66ed73fd5dc68a210412eea643eb20eb75a135',
    license: 'Gemma Terms of Use',
    notes: '4-bit K-quant GGUF from ggml-org; 32k context, multilingual.',
  );

  static const ModelSpec llama32 = ModelSpec(
    id: 'llama-3.2-1b-instruct-q4_k_m',
    displayName: 'Llama 3.2 1B Instruct (Q4_K_M)',
    role: ModelRole.llm,
    fileName: 'Llama-3.2-1B-Instruct-Q4_K_M.gguf',
    url: 'https://huggingface.co/bartowski/Llama-3.2-1B-Instruct-GGUF/resolve/'
        '067b946cf014b7c697f3654f621d577a3e3afd1c/'
        'Llama-3.2-1B-Instruct-Q4_K_M.gguf',
    sizeBytes: 807694464,
    sha256: '6f85a640a97cf2bf5b8e764087b1e83da0fdb51d7c9fab7d0fece9385611df83',
    license: 'Llama 3.2 Community License',
    notes: '4-bit K-quant GGUF from bartowski; 128k context.',
  );

  static const ModelSpec bgeSmall = ModelSpec(
    id: 'bge-small-en-v1.5-q8_0',
    displayName: 'BGE small en v1.5 (Q8_0, 384-d)',
    role: ModelRole.embedder,
    fileName: 'bge-small-en-v1.5-q8_0.gguf',
    url: 'https://huggingface.co/CompendiumLabs/bge-small-en-v1.5-gguf/resolve/'
        'd32f8c040ea3b516330eeb75b72bcc2d3a780ab7/bge-small-en-v1.5-q8_0.gguf',
    sizeBytes: 36806944,
    sha256: 'ec38e8da142596baa913124ae50550de284b6916bf59577ef2f0cb9660c2f514',
    license: 'MIT',
    notes: '33M-parameter English embedder; 512-token window.',
  );

  static const List<ModelSpec> llms = [gemma3, llama32];
  static const List<ModelSpec> embedders = [bgeSmall];

  static ModelSpec llmById(String? id) =>
      llms.firstWhere((m) => m.id == id, orElse: () => gemma3);
}
