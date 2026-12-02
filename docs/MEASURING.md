# Measuring tok/s, RAM and recall on your own phones

Goal: numbers that are **reproducible** (same build, same questions, same
conditions) and **honest** (you state device, model, backend and how you measured).
Plan for 30-45 minutes per phone.

## 0. What the app measures

| Metric | Definition (see `QueryMetrics`) |
|---|---|
| **Decode tok/s** | `(output_tokens − 1) / (t_last_token − t_first_token)`. Tokens counted with the model's own tokenizer. Prefill excluded. |
| **TTFT** | Prompt submitted → first generated text. Includes prompt prefill (about 1k tokens for 5 passages). |
| **Prefill tok/s** | `prompt_tokens / TTFT` (approximation: the template adds a few tokens). |
| **Peak RAM** | Highest process **RSS** sampled every 100 ms while an answer is generated. Also shown: lifetime `maxRss` and current RSS. |
| **Retrieval latency** | Query embedding + vector search + FTS5 + fusion + hydration. |
| **Fully on-device %** | (local answers + local "I don't know") / all questions. |
| **Recall@k / MRR** | From the Eval tab (see section 5). |

## 1. Build a release (or profile) app

Debug builds use a JIT and extra checks, so never measure in debug.

```bash
dart run tool/bootstrap.dart
flutter run --release            # or: flutter run --profile  (lets you attach DevTools)
# Android only, to install the APK directly:
flutter build apk --release && adb install -r build/app/outputs/flutter-apk/app-release.apk
```

## 2. Prepare the phone (each run)

1. Charge to **> 50 %**, unplug, and turn **battery saver off**.
2. Close other apps. Leave the phone idle for 5 minutes so it is **cool**:
   thermal throttling can halve tok/s.
3. In the app, open **Models** and download *BGE small* plus the LLM you're testing.
   Do this on Wi-Fi.
4. Turn on **airplane mode**. This proves the measurement is fully offline.
5. **Library → Load sample corpus** (or clear the library first if you've imported
   other files).
6. **Settings**: retrieval *Hybrid*, passages *5*, cloud fallback **off**. Set GPU
   offload to whichever setting you're measuring.

## 3. Warm up, reset, run

1. Ask two throwaway questions. The first loads the model (mmap, page faults) and
   is not representative.
2. **Metrics → Reset**.
3. Ask these 10 questions, one at a time. Wait for each answer to finish:

   1. How many days of paid annual leave do employees get?
   2. What is the per diem for international trips?
   3. What should I do if my laptop is stolen?
   4. How does stock option vesting work at Orion Labs?
   5. What does error E14 mean on the X200?
   6. How much clearance is needed above the outdoor unit?
   7. How long does Boost mode run?
   8. What water pressure is normal for the heating system?
   9. Which framework was chosen for the Atlas check-in app?
   10. What hydration does the standard sourdough loaf use?

4. Open **Metrics**: read median decode tok/s, median TTFT, peak RAM, median
   retrieval latency and the fully-on-device %. Tap **Copy results row**, which
   copies a Markdown row for the README table.
5. Repeat steps 2-4 **three times** and report the **median of the three medians**.
   Note the spread too: thermal drift shows up here.
6. To compare: toggle **GPU offload** and repeat, then switch the model under
   **Models → Use this model** and repeat.

## 4. Cross-check RAM with the OS tools

The in-app number is RSS. It counts resident pages of the memory-mapped model file
plus llama.cpp's KV cache and buffers. The OS kill decisions use slightly
different numbers, so record one of these as well while an answer is streaming.

**Android (PSS, what Android's low-memory killer and Studio's profiler show):**

```bash
adb shell pidof com.biosonline.private_doc_assistant
adb shell dumpsys meminfo com.biosonline.private_doc_assistant | sed -n '1,40p'   # TOTAL PSS / TOTAL RSS
# or sample once a second during an answer:
while true; do adb shell dumpsys meminfo com.biosonline.private_doc_assistant | grep -E "TOTAL (PSS|RSS)"; sleep 1; done
```

Android Studio → *Profiler → Memory* also works with a `--profile` build.

**iOS (phys_footprint, what jetsam uses):** run from Xcode
(`open ios/Runner.xcworkspace`, select your phone, *Product → Profile* or Run),
then open the *Debug navigator → Memory* gauge while an answer streams.
*Instruments → VM Tracker / Allocations* gives detail. Expect footprint to be
lower than RSS, because clean mmapped model pages are not "dirty" memory.

## 5. Recall and MRR

1. Make sure the sample corpus is imported. The Eval screen warns if any expected
   document is missing.
2. **Eval → Bundled set (50 q) → Run.** It takes about a minute: 150 retrievals
   plus 10 router checks. No LLM is involved.
3. **Copy Markdown** and paste it into the README's second results table.
4. Retrieval quality is deterministic for a given embedding model and corpus.
   Only latency varies by phone, so you need recall from one phone and latency
   from all of them.
5. For a meaningful dense vs keyword vs hybrid comparison, build your own set.
   Import 5-20 of your real PDFs, write 30-50 questions in the JSON format from
   the README, note the page that answers each one, and use **Load JSON…**.
   Phrase about half the questions in different words from the document.

## 6. Record the context with every number

```
Phone model / SoC / RAM:      e.g. Pixel 8 / Tensor G3 / 8 GB
OS version:                   Android 16 (build …) / iOS 26.x
App build:                    git commit or zip date, release mode
Model / quant:                Gemma 3 1B Q4_K_M (806 MB)
Backend:                      CPU (gpuOffload off) / GPU (Metal / Vulkan)
Context / prompt:             4096 ctx, 5 passages, ~1k prompt tokens
Conditions:                   airplane mode, 70 % battery, cool start, run 2 of 3
```

## 7. Sanity checks for your numbers

* Decode is limited by memory bandwidth. A rough ceiling is bandwidth ÷ model
  bytes (~0.8 GB). Phones with 50-70 GB/s top out around 60-80 tok/s, and
  real-world 1B Q4 decoding is commonly 15-40 tok/s. Numbers far above the
  ceiling mean the token count is wrong.
* TTFT should grow roughly linearly with prompt length. Try 3 vs 8 passages in
  Settings to see it.
* If tok/s falls on each successive run, the phone is throttling. Let it cool
  down and report it.
