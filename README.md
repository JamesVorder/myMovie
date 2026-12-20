# myMovie

Turn a folder of video clips into a single movie on your Mac. Arrange clips by recording date, drag them into a different order, and add title cards between scenes. Export a 1080p QuickTime movie at 30 or 60 fps with the original audio.

**Your clips stay where they are.** A project saves the edit as a small JSON file. Export creates a separate movie you can share.

[Download and run](#download-and-run) · [Make a movie](#make-a-movie) · [Run the tests](#run-the-tests) · [Architecture](#architecture) · [Contribute](#contribute)

## Download and run

**[Download myMovie 1.0 for Apple silicon](https://github.com/JamesVorder/myMovie/releases/download/v1.0/myMovie-1.0-arm64.dmg)** · macOS 14 or later

Open the DMG, drag **myMovie** into **Applications**, then eject the disk image and launch myMovie from Applications. No developer tools are required.

This build uses an ad hoc signature and has no Apple notarization. macOS may block the first launch. Review [Apple’s guidance for opening downloaded apps](https://support.apple.com/en-us/102445) and only proceed if you trust the download. The [release page](https://github.com/JamesVorder/myMovie/releases/tag/v1.0) includes a SHA-256 checksum.

## Build from source

To build locally, use Apple's Swift compiler and [just](https://github.com/casey/just), a command runner.

### 1. Install the tools

If you don't already have Xcode or the Command Line Tools, run this and finish the installer before continuing.

```sh
xcode-select --install
```

If you use [Homebrew](https://brew.sh/), install `just` with the following command. You can also use the [just installation guide](https://just.systems/man/en/installation.html).

```sh
brew install just
```

### 2. Get the source

Choose either method.

- **Download a ZIP** from [GitHub](https://github.com/JamesVorder/myMovie/archive/refs/heads/main.zip), unzip it, then run `cd ~/Downloads/myMovie-main` if you used the default Downloads folder.
- **Clone with Git** if you plan to contribute or pull updates.

```sh
git clone https://github.com/JamesVorder/myMovie.git
cd myMovie
```

### 3. Launch the app

From the folder containing the [justfile](justfile), run

```sh
just run
```

This builds, locally signs, and opens `myMovie.app`. You can open it again from Finder. Use `just build` to compile without launching. After changing the code, let any export finish, quit the old app, then run `just run` again.

**First launch** opens an empty timeline. Choose **Add clips** (⌘I) for videos from any folder or **Open project** (⌘O) for a saved edit. The app only loads footage you select or reference in a project. On later launches it restores your last working timeline.

## Make a movie

1. **Add and arrange clips.** Each batch starts in recording-date order, oldest first. Select a row to insert new clips after it, or leave the selection empty to append them. Drag rows or use the arrows to reorder. Sorting by date keeps title cards in place. Clips without a recording date use the file creation date when available.
2. **Add a title.** Choose **Add title** to place a card at either end or beside the selected row. Double-click an existing card to edit it. Choose a preset, then switch between **Title** and **Subtitle** to set fonts, colors, sizes, and effects independently. The font browser matches all selected tags.
3. **Preview the timing.** Cards last 0.5–120 seconds. Optional fades from and to black each take 0.1–10 seconds and count toward the total. Leave at least 0.1 seconds fully visible.
4. **Save your project** with ⌘S. Use ⇧⌘S for a separate copy. The app also restores the last working timeline as an untitled copy. Save explicitly to update a named project.
5. **Export your movie.** Choose 30 or 60 fps, click **Export movie**, and choose a new MOV filename. The save dialog suggests your Movies folder and uses the project name when available. Finder reveals the finished file after playback, duration, and track checks. Quitting during export offers to keep going or cancel and remove the partial movie.

### Which file should I share?

| File | What it contains |
| --- | --- |
| `.mov` | The finished movie. Send this to someone who wants to watch it. |
| `.mymovie.json` | The timeline, absolute clip paths, dates, durations, styled cards, fades, and frame rate. Another editor also needs the source videos. |

If a clip moves, select its **Missing** row and click **Replace** to reconnect it. **Remove clip** only removes the timeline entry. The summary includes missing clips, and export waits until you replace or remove them.

The movie summary estimates file size from sample exports at 10.8 Mbps for 30 fps and 16.2 Mbps for 60 fps. Motion, detail, and time spent on static cards affect compression. The app reports the actual size after export.

## Run the tests

From the repository root, run

```sh
just test
```

No camera footage or Desktop access is required. The command creates an empty `test/` folder if needed. The suite generates a temporary video with a silent audio track, then renders a 4.4-second movie with a fading title between two excerpts. Look for **Export and cancellation passed** and a successful exit.

**Try your own footage.** Drop MOV, MP4, or M4V files directly into `test/` and rerun `just test`. The suite includes them in the timeline duration check and exports up to one second of each. Git ignores this folder. The suite leaves your inputs alone and cleans up generated media in a separate temporary directory.

[The test runner](Test.swift) also covers font filters, older saved cards, project round trips, file size estimates, fade brightness, incomplete exports, and cancellation cleanup.

The tests run without the editor window. For UI changes, also launch the app and try the affected workflow manually.

## Architecture

myMovie is a native Swift app. SwiftUI handles the timeline and editor, AppKit draws title cards, and AVFoundation composes and exports the movie.

| File | Responsibility |
| --- | --- |
| [Editor.swift](Editor.swift) | App entry point, timeline, card editor, project dialogs, progress, and quit handling |
| [Project.swift](Project.swift) | Clip metadata, workspace restoration, JSON persistence and validation, duration and file size calculations |
| [Movie.swift](Movie.swift) | Timeline items, card video generation, track layout, export checks, and cleanup |
| [Style.swift](Style.swift) | Shared title and subtitle rendering for preview and export |
| [Fonts.swift](Fonts.swift) | Installed font discovery, classification, search, and filtering |
| [justfile](justfile) and [Info.plist](Info.plist) | Build recipes, app bundle metadata, and file access description |

A project stores an ordered list of items. A clip points to a video file. A title card stores text and styling. At export, the app renders cards into temporary video segments, fits clips into a 1920 × 1080 frame without cropping, and assembles the tracks in timeline order. It writes to a hidden file beside the destination until validation succeeds.

## Contribute

Coding assistants can start with [AGENTS.md](AGENTS.md).

Bug reports and small, focused changes are welcome. For a bug, include your macOS version, steps to reproduce, and what you expected and saw. For export problems, include the input format, frame rate, and any error message.

1. Clone the repository, then create a branch with `git switch -c fix/short-description`.
2. Make the change and add a regression check in [Test.swift](Test.swift) where practical. If you change project fields, keep older projects readable.
3. Run `just build` and `just test`. For visible changes, try the workflow with `just run` and include a screenshot using nonpersonal footage.
4. Review `git status` and your diff. Keep personal videos, project JSON files, local paths, and build output out of the commit.
5. Push your branch and open a pull request against `main`. Describe the change, how you tested it, and any limitations.
