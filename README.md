# Private Doc Assistant

An offline-first, privacy-focused document assistant for **Android and iOS**, built with Flutter. Import PDFs, Markdown files, and `.txt` notes, then ask questions directly on your device—with page-level `[n]` citations, lexical + vector hybrid retrieval, and automatic abstention when your documents do not support an answer.

---

## Highlights

- **On-device RAG pipeline**: Page-aware chunking (`120`-word windows with `30`-word overlap), on-device BGE embeddings, SQLite **vector search** (exact Float32 cosine scan or optional `sqlite-vec`), and **FTS5 BM25** keyword search fused with **Reciprocal Rank Fusion (RRF)**.
- **On-device 1B LLM inference**: Runs quantized 4-bit GGUF models (**Gemma 3 1B Instruct** or **Llama 3.2 1B Instruct**) locally via `llama.cpp` (`llamadart`), with optional GPU offload.
- **Resumable model downloads**: Models are not bundled in the app binary. First-run downloads stream to `.part` files with HTTP `Range` resume support, `206`/`Content-Range` validation, and background-isolate **SHA-256** verification against pinned Hugging Face commits.
- **Grounded answers & two-stage abstention**:
  1. Pre-generation confidence routing decides between *abstain*, *on-device generation*, or *cloud fallback* (if enabled).
  2. Post-generation lexical grounding checks citations and word overlap against cited passages, falling back to `"I don't know"` when unsupported.
- **Optional cloud fallback (off by default)**: Bring your own OpenAI-compatible `/chat/completions` endpoint and API key (stored in Keychain / Android Keystore via `flutter_secure_storage`). Cloud responses are always clearly badged (**Left device**).
- **Built-in Metrics & Retrieval Eval**:
  - **Metrics**: Decode tok/s, time-to-first-token (TTFT), prefill speed, retrieval latency, peak process RSS (sampled every 100 ms), and % of queries handled fully on-device.
  - **Eval**: 50-question labelled eval set + unanswerable calibration set comparing **dense-only**, **keyword-only**, and **hybrid** retrieval via **Recall@1**, **Recall@5**, and **MRR@10**, with Markdown & CSV export.
- **Clean ports-and-adapters core**: All chunking, retrieval, routing, prompting, metrics, downloader, and evaluation logic is pure Dart with zero Flutter or plugin imports, tested with deterministic fakes.

---

## Quick Start

### Prerequisites

- **Flutter**: `>=3.50.0` (Dart `^3.10.7`)
- **Android**: Android SDK + NDK (minSdk `26`)
- **iOS**: Xcode + CocoaPods (deployment target `16.4`, macOS required for iOS builds)
- **Internet access on first build**: Native build hooks fetch/compile `llama.cpp`, SQLite, and PDFium.

### Setup & Run

```bash
git clone https://github.com/BioSOnline/private_doc_assistant.git
cd private_doc_assistant

flutter pub get
dart run tool/bootstrap.dart   # verifies/patches Android & iOS platform settings
flutter run --release          # run on a connected physical device for realistic performance
```

> **Note:** `tool/bootstrap.dart` is idempotent. Pass `--ios-increased-memory` if you want to include the iOS `com.apple.developer.kernel.increased-memory-limit` entitlement (requires a paid Apple Developer team).

### First Launch on Device

1. Open **Models** (chip icon in the app bar) and download **BGE small en v1.5** (~37 MB) plus either **Gemma 3 1B Instruct** (~806 MB) or **Llama 3.2 1B Instruct** (~808 MB).
2. Open **Library → Load sample corpus** (or import your own PDF, `.md`, or `.txt` files).
3. Switch to **Ask** to query your documents, **Metrics** to inspect latency/throughput/RAM, or **Eval** to benchmark retrieval modes.

---

## Architecture

### Pipeline Overview

```text
Ingest:
  File (.pdf / .md / .txt)
    ──▶ TextExtractor (PDFium per page / plain text)
    ──▶ TextCleaner + Chunker (120 words, 30 overlap, primaryPage tracking)
    ──▶ DocumentStore (SQLite, SHA-256 dedupe, rollback on failure)
    ──▶ Embedder (BGE-small batches of 16) ──▶ VectorStore + FTS5 KeywordIndex

Ask:
  Question
    ──▶ HybridRetriever (Vector top-20 ∥ FTS5 BM25 top-20 ──▶ RRF k=60 ──▶ top-k)
    ──▶ ConfidenceEstimator + RoutingPolicy (abstain / on-device / cloud)
    ──▶ PromptBuilder ([n] numbered sources with file & page)
    ──▶ TextGenerator (streamed tokens)
    ──▶ GroundingChecker (citation + lexical support check)
    ──▶ QueryMetrics persisted ──▶ UI answer + citation chips + route badge
```

### Project Layout

```text
lib/
  main.dart                         App entry point (pdfrx init + AppController)
  src/
    core/                           Pure Dart domain & RAG logic (no Flutter/plugin imports)
      models.dart                   Shared immutable records (Chunk, StoredChunk, RankedHit, ...)
      ports.dart                    Interfaces: Embedder, VectorStore, KeywordIndex,
                                    DocumentStore, TextExtractor, TextGenerator/LlmEngine, MemoryProbe
      text/                         TextCleaner, tokenizer + safe FTS5 query builder, Chunker
      retrieval/                    Bm25Index, RrfFusion, vector math, InMemoryVectorStore, HybridRetriever
      rag/                          ConfidenceEstimator, RoutingPolicy, PromptBuilder, GroundingChecker, AskService
      ingest/                       IngestionService (extract -> chunk -> embed -> transactional index)
      eval/                         EvalSet parser (JSON/JSONL), Recall@k / MRR metrics, EvalRunner
      metrics/                      QueryMetrics, MetricsSummary
      download/                     ModelCatalog (pinned HF URLs + SHA-256), resumable ModelDownloader
      llm/chat_sse.dart             OpenAI-compatible SSE stream parser
      settings/                     AppSettings, SettingsRepository, SecretStore ports
    infra/                          Platform & plugin adapters
      llm/llamadart_adapters.dart   LlamaDartLlm (chat) & LlamaDartEmbedder (BGE)
      storage/sqlite_storage.dart   SQLite schema, BLOB & sqlite-vec vector stores, FTS5, repos
      extract/text_extractors.dart  PDFium (pdfrx) & plain-text file extractors
      cloud/                        OpenAI-compatible streaming HTTP client
      system/                       RSS MemoryProbe, dart:io HTTP adapter, SecureSecretStore
    app/                            AppController (composition root & state) & ChatController
    ui/                             Material 3 UI: Library, Ask, Metrics, Eval, Models, Settings
assets/
  sample_corpus/                    Fictional demo corpus (2 PDFs, 1 Markdown, 1 text log)
  eval/                             50-question eval_set.json + unanswerable.json
test/                               Unit tests, SQLite integration tests, widget tests & fakes
tool/
  bootstrap.dart                    Platform configuration patcher (Android/iOS)
  verify.sh                         Full CI/verification helper script
  build_sqlite_vec.sh               Optional static sqlite-vec amalgamation builder
  python/                           Independent reference implementations & corpus generator
docs/
  MEASURING.md                      Reproducible mobile benchmarking guide
```

---

## Key Design Decisions

| Area | Choice | Rationale |
|---|---|---|
| **LLM Runtime** | `llamadart` (`llama.cpp` GGUF) | Runs ungated Gemma 3 1B and Llama 3.2 1B Q4_K_M models plus BGE embeddings through one native runtime, with token counts, cancellation, and minSdk 26 support. Isolated in `llamadart_adapters.dart`. |
| **Chunking** | `120` words, `30` overlap; tail `<30` merged | Preserves facts across page boundaries while tracking `pageStart`, `pageEnd`, and `primaryPage` for accurate citations within a 4k context budget. |
| **Embeddings** | `bge-small-en-v1.5-q8_0` (384-d) | Fast CPU/mobile embedding with L2 normalization and query instruction prefix (~37 MB download). |
| **Vector Search** | Exact cosine scan (default) / `sqlite-vec` (opt-in) | Exact scan over contiguous Float32 vectors takes milliseconds at personal-library scale (<=20k chunks) with zero approximation error; `sqlite-vec` can be statically compiled in. |
| **Keyword Search** | SQLite FTS5 (`porter unicode61 remove_diacritics 2`) | Catches exact codes and identifiers (`E14`, `TX-200-DH`) that dense vectors blur; query tokens are quoted and OR-ed to prevent FTS5 syntax injection. |
| **Hybrid Fusion** | Reciprocal Rank Fusion (`k = 60`, top-20 per arm) | Rank-based fusion avoids brittle score calibration between unbounded BM25 scores and cosine similarity. |
| **Confidence Routing** | `0.6 * cosine + 0.25 * overlap + 0.15 * keyword` | Scores `< 0.20` abstain locally; `< 0.45` route to cloud only if opted in; otherwise run locally. Thresholds are configurable in Settings. |
| **Grounding Guard** | Citation check + `>= 45%` content-word overlap | Catches unsupported claims from small 1B models and replaces ungrounded outputs with `"I don't know"` (original draft stays inspectable). |
| **Privacy & Storage** | App-private SQLite + `allowBackup="false"` | Imported source copies are deleted immediately after indexing; API keys are stored solely in Keychain/Keystore; all cloud answers show a **Left device** badge. |

---

## Models

Model URLs in [`lib/src/core/download/model_catalog.dart`](lib/src/core/download/model_catalog.dart) are pinned to specific Hugging Face commits with verified SHA-256 digests:

| Role | Model | File | Size | License |
|---|---|---|---|---|
| **Chat LLM** | Gemma 3 1B Instruct (Q4_K_M) | `gemma-3-1b-it-Q4_K_M.gguf` | ~806 MB | Gemma Terms of Use |
| **Chat LLM** | Llama 3.2 1B Instruct (Q4_K_M) | `Llama-3.2-1B-Instruct-Q4_K_M.gguf` | ~808 MB | Llama 3.2 Community License |
| **Embedder** | BGE small en v1.5 (Q8_0, 384-d) | `bge-small-en-v1.5-q8_0.gguf` | ~37 MB | MIT |

You can cross-check the pinned LFS SHA-256 hashes against Hugging Face's API:

```bash
curl -s "https://huggingface.co/api/models/ggml-org/gemma-3-1b-it-GGUF?blobs=true" \
  | python3 -c "import sys,json;[print(s['rfilename'],s['lfs']['sha256']) for s in json.load(sys.stdin)['siblings'] if 'lfs' in s]"
```

---

## Evaluation & Benchmarking

The bundled sample corpus (`assets/sample_corpus/`) includes two fictional PDFs (an 8-page employee handbook and a 6-page heat-pump manual), Markdown meeting notes, and a plain-text sourdough log alongside a 50-question evaluation set (`assets/eval/eval_set.json`) and an unanswerable set (`assets/eval/unanswerable.json`).

- **Relevant chunk criterion**: Document filename matches and `[pageStart, pageEnd]` covers the expected page.
- **Metrics reported**: `Recall@1`, `Recall@5`, `MRR@10`, mean/p90 retrieval latency, and a router calibration breakdown across answerable vs. unanswerable queries.
- **Device measurement protocol**: See [`docs/MEASURING.md`](docs/MEASURING.md) for step-by-step release-mode benchmarking of decode tok/s, TTFT, RSS/PSS/`phys_footprint`, and retrieval recall.

---

## Testing & Verification

Run static analysis and unit/SQLite/widget tests locally (no physical phone required):

```bash
flutter analyze
flutter test
```

Or run the full end-to-end verification script (bootstrap + analyze + tests + release build):

```bash
./tool/verify.sh
```

The `tool/python/` directory also contains independent Python reference implementations (`reference.py`) used to cross-check BM25, RRF, chunking, and confidence math, plus `validate_sql.py` for testing FTS5 queries directly against SQLite.

---

## Optional: Enabling `sqlite-vec`

Exact cosine scan is the default backend. To compile `sqlite-vec` statically into the bundled SQLite amalgamation (compatible with both Android and iOS):

```bash
./tool/build_sqlite_vec.sh
# Uncomment the `hooks:` block at the bottom of pubspec.yaml
flutter clean && flutter pub get
```

At startup, the app checks `SELECT vec_version()` and automatically switches to the `vec0` vector store when available (visible under **Settings → Data**).

---

## Cloud Fallback

Cloud fallback is **disabled by default**. To enable it:

1. Open **Settings → Cloud fallback** and turn on **Allow cloud fallback**.
2. Configure an OpenAI-compatible base URL (OpenAI, OpenRouter, Groq, or a local OpenAI-compatible server), model name, and API key.
3. Passages are sent off-device only when retrieval confidence falls below `cloudBelow` (default `0.45`) or when you explicitly tap the cloud action before sending.

---

## Roadmap & Known Limitations

- **Scanned PDFs**: No OCR yet; image-only PDFs are rejected with an error message (future: ML Kit / Apple Vision).
- **Lexical grounding**: Post-generation grounding uses citation validation and content-word overlap rather than an NLI cross-encoder.
- **Reranking**: Adding a lightweight cross-encoder reranker over the fused top-20 candidates would improve precision on larger corpora.
- **Multilingual embeddings**: Default embedder is English (`bge-small-en-v1.5`); swapping in a multilingual GGUF embedder is supported via `ModelCatalog`.
- **Background transfers**: Model downloads resume cleanly via HTTP `Range` requests on relaunch, though true OS background transfer plugins are not yet wired.

---

## Troubleshooting

- **First build fails offline**: Native hooks download/compile `llama.cpp`, SQLite, and PDFium on the first build; ensure internet access (plus `cmake` and `clang` on Linux CI).
- **iOS deployment target mismatch**: Re-run `dart run tool/bootstrap.dart` to enforce iOS `16.4`, then run `cd ios && pod install`.
- **Memory pressure on 4 GB iPhones**: Stick to Gemma 3 1B Q4_K_M, close background apps, or configure with `dart run tool/bootstrap.dart --ios-increased-memory`.
- **Android GPU toggle**: GPU offload is off by default; compare CPU vs. GPU in **Settings**, as CPU NEON/i8mm kernels can outperform some mobile GPUs.
