# OffRead — design brief

OffRead is an offline-first iOS text-to-speech reader. The user imports a
document once (on Wi-Fi if needed), then listens anywhere — on a plane, on a
train, in a tunnel — with no account, no cloud and no subscription. Documents
never leave the phone.

## Why this product

Research into existing offline readers (December 2026):

| App | What it does | Voices | Price |
|---|---|---|---|
| Voice Dream Reader | PDF, EPUB, Word, web articles, Bookshare; bookmarks, highlighting | 36 built-in iOS voices + 200 premium Acapela/NeoSpeech/Ivona voices, all offline | Subscription required |
| Speech Central | PDF (incl. scanned/two-column), EPUB, DOCX, PPTX, HTML, TXT, RTF, Markdown; strips headers/footnotes | System voices, third-party voice apps (Piper, ToBe SAID), optional bring-your-own-key cloud voices | One-time Pro unlock |
| Local TTS / KO Reader | PDF, e-books, articles read with Kokoro-82M neural voices | Kokoro-82M / Supertonic, fully on-device | One-time lifetime |
| Piper – Neural TTS | System-wide neural voice engine for VoiceOver and Spoken Content | Piper voices, downloaded per language | Free |

Lessons:

1. The job is "turn my documents into an audiobook", not "AI chat". Listening
   beats reading for commutes, walks, chores and flights.
2. Offline is the differentiator against Speechify-style cloud readers:
   privacy (legal, medical, work documents), aeroplane mode, no per-character
   fees, no account.
3. Voice Dream moving to a subscription angered long-time users; a one-time
   price is an opening.
4. Document sources matter more than the voice: Files/iCloud, share sheet,
   Safari articles, email attachments, scanned paper.

## Where documents come from

- **Files app / iCloud Drive / AirDrop / Mail attachments** via the document
  picker for PDF, EPUB, TXT, Markdown, RTF and HTML.
- **Share to OffRead** from Safari, Files or another app. Choose OffRead,
  tap Save, wait for Done and open the library to listen. Cancel abandons
  the share before publication.
- **Paste text** from any app.
- **Web article URL**: fetched once while online, cleaned to readable text,
  stored locally, then listened to offline.
- **Camera scan**: VisionKit document scanner + Vision OCR, fully on-device.
- **EPUB e-books**: only DRM-free EPUBs can be imported. Kindle, Apple Books
  Store and most commercial e-book platforms use DRM and cannot be opened by
  third-party apps — this is a legal/technical limit every reader app shares.
  Sideloaded or DRM-free EPUB files work.

## Share extension and inbox

The app embeds `OffReadShare.appex` (`org.offread.OffRead.Share`). The app
and extension both have access to the `group.org.offread.OffRead` App Group.
Only the app opens SwiftData. Its model configuration keeps the original
private library location across upgrades.

The SwiftUI sheet processes attachments sequentially after Save. It keeps
the extension context and item providers on the main actor. Provider
callbacks copy temporary files before returning. A file URL takes priority
over a generic URL, and a link takes priority over an accompanying caption.

| Shared content | What the extension saves | What the app imports |
| --- | --- | --- |
| Web page | Article title, source and extracted paragraphs in JSON | A local `Reading` without fetching the URL again |
| Page that could not be extracted | Original web URL in a `.link` file | A fresh article request when the app becomes active |
| Selected plain text | UTF-8 text in a `.snippet` file | A `Reading` titled from the first sentence |
| PDF, EPUB, TXT, MD or RTF | A file copy with its document extension | The existing file importer, including PDFKit and EPUB parsing |

Both targets compile `Article.swift`, `HTML.swift`, `TextProcessing.swift` and
`ShareInbox.swift`. The ephemeral fetch streams static HTML or plain text.
The extension allows 2 MiB and 12 seconds per request. The app allows up to
8 MiB. A failed download or empty extraction produces a **Link saved**
message so the user knows to reopen OffRead online. Documents have a
128 MiB limit. The app handles document parsing and sentence tokenization.

Each share starts in a hidden directory under `Inbox`. A single rename
publishes the completed batch. The app ignores partial batches and clears
abandoned staging directories after a day. A single importer across windows
scans at launch and each time the app becomes active. It processes local
items before deferred links and scans again if another foreground event
arrives during import.

The app compares transcripts among books with the same sentence count.
An identical transcript preserves the existing title and listening position.
The app removes an inbox item after a successful SwiftData save or a
duplicate match. Failed items stay visible under **Pending shares** for
automatic retry or manual discard. Other items continue importing.

## Voice engines (local models)

1. **Apple system voices (`AVSpeechSynthesizer`)** — v1 engine. Free, built
   into iOS, works offline, many languages, enhanced/premium voices can be
   downloaded in iOS Settings. Zero app size, zero licensing risk.
2. **Kokoro-82M** — planned v2 neural engine. 82M-parameter StyleTTS2 model,
   Apache-2.0 weights, 54 voices in 8 languages, 24 kHz output, Core ML
   conversions exist and run faster than real time on iPhone. Needs a
   grapheme-to-phoneme front end; avoid GPL eSpeak-NG in a commercial binary.
   Model download (~90–350 MB depending on quantisation) on first use.
3. **Piper** — alternative neural engine, many languages, small per-voice
   ONNX models, but the engine is GPL-3.0 and each voice carries its own
   dataset licence (some exclude commercial use). Audit before shipping.
4. **Supertonic** — multilingual (~99M, 31 languages), used by Local TTS.

The app therefore defines a `SpeechEngine` protocol so engines can be added
without touching the reader UI.

## v1 scope (this repository)

- SwiftUI app, iOS 18+, Swift 6, no third-party dependencies.
- Library (SwiftData): imported documents with title, source, progress,
  last-listened date; swipe to delete; search.
- Import through the document picker (PDF/EPUB/TXT/MD/RTF/HTML), share
  extension, pasted text, web URL or camera scan with OCR. A bundled sample
  makes the app usable immediately.
- Parsing: PDFKit text extraction with page structure; EPUB via a small
  built-in ZIP reader (stored + deflate) reading container.xml, the OPF
  spine and XHTML chapters in order; HTML/TXT/MD/RTF to clean paragraphs.
  Text cleanup: join hyphenated line breaks, drop repeated page headers/
  footers and bare page numbers where safely detectable.
- Reader: sentence-by-sentence playback, current sentence highlighted and
  auto-scrolled, tap any sentence to listen from there, previous/next
  sentence, play/pause, speed control, voice picker grouped by language,
  sleep timer, progress saved per document and restored.
- Background playback (audio background mode), lock-screen Now Playing info
  and remote commands (play/pause/skip), AirPods controls.
- Export a document's narration to an audio file using
  `AVSpeechSynthesizer.write` and share it.
- Settings: default voice, rate, pitch, highlight toggle, keep-screen-on.
- Unit tests for text cleanup and chunking, EPUB/ZIP parsing, persistence,
  inbox publication, file copying, link retries and duplicate handling.

## Roadmap

- Kokoro-82M neural voices with on-demand model download.
- Pronunciation dictionary, bookmarks and notes export.
- DOCX/PPTX import, Bookshare, DAISY.
- iCloud sync of library and positions; Apple Watch remote; CarPlay.
