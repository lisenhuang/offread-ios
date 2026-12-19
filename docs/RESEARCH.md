# OffRead research summary

This summarizes the December 2026 snapshot in the [design brief](DESIGN.md). Product offerings, prices, model sizes and license descriptions below reflect that brief. Check them again before making a purchasing, licensing or distribution decision.

## What existing readers offer

| Product | Strength in the brief | Commercial model |
| --- | --- | --- |
| Voice Dream Reader | PDF, EPUB, Word, web and Bookshare, with highlighting, bookmarks and a large offline voice catalog | Subscription |
| Speech Central | Broad document support, scanned and multi-column PDFs, layout cleanup, system and third-party voices, optional cloud voices | One-time Pro purchase |
| Local TTS / KO Reader | Audiobook-style playback using local Kokoro or Supertonic voices | Lifetime purchase |
| Piper – Neural TTS | Downloadable language packs that work through system accessibility features | Free |

A typical session starts with a file or article already in another app. The first useful outcome is hearing it on a commute, while doing chores, or in airplane mode. That makes a short import path, reliable resume and lock-screen controls essential. Local synthesis also avoids per-character charges and sending sensitive text to a speech service. The response to Voice Dream's subscription change suggests an audience for a one-time purchase.

## Where documents come from

| Source | v1 approach | Constraint |
| --- | --- | --- |
| Files, iCloud Drive, AirDrop and email | Document picker and Open In registration, then local text extraction | A provider may need a connection to deliver the initial copy |
| Text in another app | Paste in the editor and optionally supply a title | Formatting is reduced to readable text |
| Safari or another browser | Fetch a URL once, prefer the article or main element, remove page furniture, save text | Login-only and script-rendered pages may require pasting |
| Printed pages | VisionKit captures pages and Vision recognizes text on device | Recognition quality depends on lighting, focus and layout |
| E-books | Follow the EPUB container, package manifest and reading order | DRM-free files work. Protected Kindle and store purchases generally cannot be imported |

A dedicated share extension would simplify Safari handoff in a later release. The v1 app can already receive supported files through the system's document handling.

## Local speech engines

| Engine | Trade-offs from the brief |
| --- | --- |
| Apple system voices | Built into iOS, multilingual, offline once installed, no model bundled in the app. Additional enhanced and premium voices can be downloaded in Settings. |
| Kokoro-82M | A StyleTTS2-based model with 82 million parameters. The brief lists Apache-2.0 weights, 54 voices in eight languages, 24 kHz output and roughly 90 to 350 MB per model depending on quantization. Existing Core ML conversions suggest real-time iPhone playback is feasible. |
| Piper | Small per-voice ONNX models and broad language coverage. The brief flags GPL-3.0 engine terms and separate dataset licenses, including potential commercial restrictions. |
| Supertonic | A multilingual alternative used by Local TTS. The brief describes about 99 million parameters and 31 languages. Device benchmarks and distribution terms still need review. |

Apple voices meet v1's offline and installation goals. The app keeps voice selection, playback and export behind the same Swift protocol. The system implementation uses Apple's [speech synthesis buffer API](https://developer.apple.com/documentation/avfaudio/avspeechsynthesizer/write%28_%3Atobuffercallback%3A%29) to render narration.

For a Kokoro trial, measure time to first sound, sustained synthesis speed, battery use and peak memory on the oldest supported hardware. Evaluate a grapheme-to-phoneme front end separately from the weights. Review the licenses for the chosen voice files, conversion tools, runtime and phonemizer before bundling anything, particularly a GPL component such as eSpeak-NG. Offer an explicit model download with size information and keep the system voice available offline.
