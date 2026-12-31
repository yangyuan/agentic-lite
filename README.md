# Agentic Lite

[Open Agentic Lite on the web](https://agentic-lite.rockstudio.org/)

Agentic Lite is a Flutter chat app that runs language models on your device with
[LiteRT-LM](https://github.com/yangyuan/litertlm). One workspace adapts from a
desktop sidebar to a tablet navigation rail and a phone drawer, including in a
browser.

## Start a chat

1. Open **Models** or use the model picker in the message box.
2. Select a model. For a CPU on desktop, start with **Gemma 4 E2B IT**. On the
   web, start with **Gemma 4 E2B IT (Web)**. Browser inference requires a secure
   context (HTTPS or localhost) and a hardware WebGPU adapter. Without one, you
   can still read and manage saved chats.
3. Choose **Download**, or **Import** a matching `.litertlm` file. Leave the app
   open through **Verifying** and **Saving**. Use **Resume** to continue an
   interrupted download, or the trash button to discard its saved portion.
   Allow space for both the model and runtime caches.
4. Choose **Use model**. Use **Hardware settings** to change the backend or
   enable the vision and audio options a model supports.
5. Write a prompt, insert a small UTF-8 text file, or use the photo and microphone
   buttons when available. You can stop a streaming reply, retry the last turn,
   reuse a prompt, and copy a reply or an individual code block.

Downloads come from the LiteRT community repositories for
[Gemma 4 E2B](https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm),
[Gemma 4 E4B](https://huggingface.co/litert-community/gemma-4-E4B-it-litert-lm)
and [Gemma 4 12B](https://huggingface.co/litert-community/gemma-4-12B-it-litert-lm).
The [catalog](lib/model/catalog.dart) pins a repository revision, file size,
and SHA-256 digest for each model. Installation checks the complete file,
including any previously downloaded bytes, before replacing a local copy.
An import must match that exact file. On startup the app checks stored sizes
without hashing every installed model again. Model availability also depends on
the hardware, driver, browser storage quota and available memory.

## Workspace

Search titles and message text, pin or rename chats, copy a conversation as
Markdown, or delete individual chats. While the app is open, each chat keeps
its own unsent draft and photos. Tap a photo to zoom in. If the app closes
during a reply, reopen the chat and retry the saved prompt. Retrying keeps the
previous answer until the replacement succeeds.

Scroll up to pause automatic scrolling during a reply. Scroll to the bottom,
select **Jump to latest**, or send a new message to follow the reply again.

**Unsaved changes** means the current window holds the latest version. Keep it
open and choose **Retry save** after freeing disk space. If another window
edited the chat, use **Save a copy** to preserve both versions.

Select **Temporary** before the first message to keep that conversation out
of history. **Settings** controls appearance, system instructions, the reply
token limit and the Enter key.

Choose **System**, **Light** or **Dark** under **Settings → Appearance**.
The accent is independent of the brightness mode. Choose a swatch or use
the eyedropper to enter six hex digits such as `#3B6C62`. The whole app updates
as you choose a theme or color. **Save changes** keeps your choices.
Closing Settings without saving restores your previous appearance.
The default is the original Agentic Lite teal.

| Action | Keyboard |
| --- | --- |
| New chat | Ctrl / Cmd + Shift + O |
| Search chats | Ctrl / Cmd + K |
| Settings | Ctrl / Cmd + , |
| Send | Enter by default, or Ctrl / Cmd + Enter |
| New line | Shift + Enter |
| Stop generating or close the drawer | Esc |

### What stays on the device

The app stores chat text and metadata as JSON, with attached images and audio
in adjacent binary files. Neither is encrypted by the app. Existing chats with
inline media remain readable. A subsequent save moves that media into separate
files. Native builds use the application support
directory. Web builds use the current origin’s Cache Storage. Clearing site data
can remove both chats and models. Use **Copy chat** to keep a text copy elsewhere.
Preferences and the chosen model are stored separately with shared preferences.

Prompts go to the local engine. Downloads, web runtime loading, and opening
external links can use the network. The deployed hostname loads Google Analytics.
The web plugin loads the LiteRT-LM JavaScript runtime when initializing a real
model. The preview build uses separate history and settings.

## Development

Use the Flutter and Dart versions specified in [pubspec.yaml](pubspec.yaml).
Apple builds use Xcode 26 or later and Swift Package Manager with iOS 15+ or macOS 12+, matching the
minimum targets in the binding's packages.
The app pins the published `litertlm` binding. That package implements
`Engine` and `Conversation` on the native platforms and the web. The app owns
model storage, chat history, preferences and UI.

```sh
flutter pub get
flutter run -d web-server --target tool/preview.dart
```

The [preview entry point](tool/preview.dart) uses a [test backend](test/preview.dart)
to stream sample replies without downloading a model or requiring a GPU.
Its settings and chat history are isolated. The production entry point,
[lib/main.dart](lib/main.dart), has
no mock switch. Run `flutter run -d windows` or `flutter run -d web-server`
to use the real engine.

```sh
flutter analyze
flutter test
flutter test --platform chrome
flutter build web --release --no-web-resources-cdn
dart tool/check_web_release.dart
```

On Windows, if the Flutter test server cannot find CanvasKit, run
`.\tool\test_web.ps1` instead of the Chrome test command. The helper temporarily
serves the SDK’s CanvasKit files from the test directory. You can set
`CHROME_EXECUTABLE` to a local Chrome or Chromium headless shell.

Serve `build/web/` from the origin root. The canonical URL is
[https://agentic-lite.rockstudio.org/](https://agentic-lite.rockstudio.org/).
The release check verifies that the compiled app references the LiteRT-LM
runtime and rejects preview strings and bundled raster files before upload.
Keep preview builds separate by adding
`--target tool/preview.dart --output=build/web-preview` to the web build.

### Working with a sibling checkout

To use local binding changes, such as a Windows build configured for a reachable
wheel mirror when `files.pythonhosted.org` is blocked, create a local
`pubspec_overrides.yaml` in this directory and run `flutter pub get`.

```yaml
dependency_overrides:
  litertlm:
    path: ../litertlm
```

Keep the override local. Remove it and run `flutter pub get` again before
committing the production lockfile.

### Headless native smoke test

After `flutter build windows --release`, put the release directory containing
the runtime DLLs on the test process’s search path. Supply an existing Gemma 4
E2B IT model. The test imports and verifies a temporary copy so the original
directory stays untouched. Allow space for the copy and executor caches.

```powershell
$env:Path = "$(Resolve-Path build\windows\x64\runner\Release);$env:Path"
flutter test --dart-define=MODEL_PATH=C:/models/gemma-4-E2B-it.litertlm tool/engine_smoke_test.dart
```

For the optional image and audio cases, add
`--dart-define=FIXTURES=C:/Repos/litertlm/example/assets` with the path to the
binding example assets. The smoke tests use a temporary directory for the
engine test and an in-memory store for the widget test. They cover the CPU
engine, streaming, cancellation, conversation replay and the chat UI without
opening a desktop window.

### Code map

- [Application interfaces](lib/application) expose chat, composer, settings and
  model operations to widgets. [Domain types](lib/model) describe visible
  messages, attachments and model choices. The [dependency test](test/architecture_test.dart)
  checks the separation of views, services and engine adapters.
- [Agent](lib/agent/agent.dart) owns a LiteRT-LM engine and replaces its
  conversation on chat switches, retries and stops. Native inference runs in
  a [worker isolate](lib/services/agent/isolate_io.dart).
- [AgentService](lib/services/agent.dart) coordinates chat actions and history.
  [EngineSession](lib/services/agent/engine_session.dart) handles startup,
  cancellation and unresponsive workers. [LiveReply](lib/services/agent/live_reply.dart)
  combines display updates while retaining the complete response. The
  [renderer](lib/widgets/rendering/markdown.dart) parses completed Markdown
  once per displayed answer and falls back to plain text for oversized input.
- [ModelService](lib/services/model.dart) and [ChatHistory](lib/services/history.dart)
  use [native and browser storage](lib/services/sediment). The
  [repository](lib/services/history/chat_repository.dart) checks revisions and
  commits a chat under the same lock. A manifest becomes visible only after
  its attachments are saved.
- [ChatPage](lib/widgets/chat_page.dart) lays out the navigation, transcript,
  composer and dialogs. Flutter draws the [landscape](lib/widgets/chat/welcome.dart)
  with `CustomPainter` and tints the [bird](assets/brand/agentic-lite.svg)
  with the active theme.
  The app bundles [DM Sans](https://github.com/google/fonts/tree/main/ofl/dmsans)
  and [DM Mono](https://github.com/google/fonts/tree/main/ofl/dmmono) with their
  licenses in [assets/fonts](assets/fonts).

### Agentic Lite logo

The [SVG master](assets/brand/agentic-lite.svg) keeps the six outline and fold
paths from the left wing, body and right wing of `agentic-app-icon-v14.svg`.
The outlines of the front panels hide the folds behind them. The background
stays transparent. Line weight and padding vary with the display size and
the platform's icon mask.

To regenerate the app, browser, Apple and Android vectors from the original artwork,
run the following from the repository root.

```sh
dart run tool/extract_logo.dart /path/to/agentic-app-icon-v14.svg
flutter test test/brand_test.dart
```

Windows renders its icon resource from the SVG master into the build directory.
iOS and macOS share an [Icon Composer file](assets/brand/AppIcon.icon) containing
a single SVG layer. The iOS launch screen uses a smaller vector from the same
source. Android uses a vector drawable and Linux loads the Flutter SVG asset.
