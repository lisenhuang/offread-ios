# 📚 OffRead

Turn a document into something you can listen to on a flight, a walk, or a train ride. OffRead saves the extracted text on your device and speaks it with an installed iOS voice. It has no account, subscription, server, or package dependencies.

**Try it offline.** Open *Down the Rabbit-Hole* in the library and press Play. Tap a later sentence to jump there. Close the reader, reopen the book, and the same sentence will be selected. The sample is a public-domain excerpt from chapter one of Lewis Carroll's *Alice's Adventures in Wonderland* (1865).

## 🎧 Features

| Area | What you can do |
| --- | --- |
| Library | Search titles and sources, see progress and listening history, swipe to delete |
| Files | Choose a PDF, DRM-free EPUB, TXT, Markdown, RTF, or HTML file, or open it from another app |
| Share to OffRead | Save a Safari article, selected text, or a document from another app for offline listening |
| Other sources | Paste text, save a web article once, or scan paper with on-device OCR |
| Reader | Follow the highlighted sentence, tap to jump, move one sentence at a time, or resume later |
| Narration | Choose an installed voice by language, set rate and pitch, and start a sleep timer |
| Background audio | Listen with the screen locked and use Now Playing or headset controls |
| Export | Render the entire document with the selected voice and share a Core Audio Format (CAF) file |

Use **+** in the library to import. Use the waveform button in the reader to change the default voice or keep the screen awake. The rate control shows the ratio to the default synthesizer setting. Timing varies by voice. To export, use the share button and keep OffRead open until the system share sheet appears. Uncompressed audio can take considerable space.

## Save from another app

1. While online, open an article in Safari and tap **Share**. You can also share selected plain text or a PDF, DRM-free EPUB, TXT, Markdown or RTF file from another app.
2. Select **OffRead** in the share sheet. Look under **More** if it is hidden. Tap **Save** and wait for **Done**, or tap **Cancel** to leave the inbox unchanged.
3. Tap **Done** to return to the source app. Open OffRead to import the saved items. Downloaded articles, text and copied files can be imported and played in airplane mode with an installed voice.

If the extension says **Link saved**, open OffRead while online to finish downloading. Items that still need attention appear under **Pending shares**. OffRead retries them when you return to the app. Swipe to discard an unwanted item. Sharing the same transcript again keeps your existing copy and listening position.

## 🛠 Build and test

1. On a Mac with Xcode 16 or later and an iOS 18 or later SDK, open **OffRead.xcodeproj** directly.
2. Choose the **OffRead** scheme and an iPhone or iPad simulator running iOS 18 or later. The app target builds and embeds **OffReadShare**. All three targets use Swift 6.
3. For device builds, select the same development team for **OffRead** (`org.offread.OffRead`) and **OffReadShare** (`org.offread.OffRead.Share`). Enable **App Groups** for both under Signing & Capabilities and register `group.org.offread.OffRead` for both App IDs. If your team needs different identifiers, keep the extension ID prefixed by the app ID and update the group in both entitlements files and `ShareInbox.groupID`.
4. Press **Command-R** to run or **Command-U** to run the hosted Swift Testing suite.

To run the tests from Terminal, substitute an installed simulator name if needed.

```sh
xcodebuild -project OffRead.xcodeproj -scheme OffRead -showdestinations
xcodebuild test -project OffRead.xcodeproj -scheme OffRead \
  -destination 'platform=iOS Simulator,name=iPhone 16'
```

The tests cover sentence splitting, cleanup, SwiftData persistence, archive integrity, raw DEFLATE, EPUB spine order, inbox publication, duplicate handling and link retries. On a real device, also check camera permission and scanning, importing from Files and Mail, background audio through a screen lock, headset commands, interruptions, the sleep timer, and sharing and replaying a complete export. Test a second launch in airplane mode with the voice already installed.

To check the extension, save a Safari article, turn on airplane mode, then launch OffRead and play it. Repeat with OffRead already in the background and a document from Files. Check selected text, cancellation and a duplicate after making playback progress. Share a link while offline, then reconnect and return to OffRead to test the retry.

The asset catalog contains the accent color and an empty universal icon slot to keep the repository text-only. Add a 1024 by 1024 app icon before distribution.

## 🧭 Architecture

```text
  Files / Open In     URL         Scan       Paste / Sample
         |             |            |              |
   PDFKit / EPUB    URLSession   VisionKit         |
   ZIP / RTF / MD     HTML       Vision OCR        |
         +-------------+------------+--------------+
                              |
                       TextProcessing
                   cleanup + NLTokenizer
                              |
                    Reading (sentences)
                              |
                SwiftData Book <----> Library
                  text + position         |
                              |           v
                              +------> Reader
                                          |
                 Now Playing <--------> Player <---- Preferences
                 remote commands          |
                                     SpeechEngine
                                          |
                                  SystemSpeechEngine
                                   /               \
                         live playback       write buffers
                                                   |
                                             AVAudioFile
                                                   |
                                               share CAF
```

The share extension and app use the same article fetcher, HTML extractor and text utilities. The extension stages content in the App Group inbox. At launch and each return to the foreground, the app processes the inbox through the import paths above. SwiftData stays in the app's private container.

Parsing runs away from the main actor. The saved transcript uses one sentence per line so playback, highlighting, progress and export agree on boundaries. The main actor owns UI state, SwiftData changes and speech controls. The audio writer consumes each buffer on the callback queue under a lock. Cancellation closes and discards the partial file.

## Import limits and privacy

- Files may need to download from their provider first. OffRead stores extracted text and metadata locally. It does not sync the library or upload documents. Device backups and user-initiated sharing are separate.
- Web import fetches the supplied URL in an ephemeral session. Use HTTPS. The app reads static HTML or plain text up to 8 MiB. The extension limits downloads to 2 MiB and 12 seconds. If extraction fails, it saves the URL for the app to retry. Pages behind a login or generated by scripts may need to be pasted.
- The shared inbox holds local copies of files, text, extracted articles or deferred URLs until import or discard. Only deferred links need a new web request in the app.
- File imports are limited to 128 MiB. The EPUB reader supports single-disk ZIP32 with stored or deflated entries. Extracted entries are limited to 16 MiB each and 64 MiB in total. Protected books and locked PDFs require an unprotected copy.
- PDF text order depends on the embedded text layer. For paper or image-only content, use **Scan pages** on a supported device. Text cleanup and article detection are heuristic.
- Settings and progress are local. Resume starts at the saved sentence. After the last sentence, Play starts again from the beginning.

## 🗺 Roadmap

- Optional Kokoro-82M voices with on-demand model downloads
- Pronunciation dictionary, bookmarks and notes export
- DOCX, PPTX, Bookshare and DAISY import
- Optional iCloud sync, Apple Watch controls and CarPlay

See the [design brief](docs/DESIGN.md) and [research summary](docs/RESEARCH.md).
