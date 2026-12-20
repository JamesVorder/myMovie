# Working on myMovie

Read [README.md](README.md) for the product walkthrough. Check `git status --short` before editing and preserve unrelated work. Keep changes focused on the requested behavior.

## Build and verify

Use Terminal at the repository root on Apple silicon with macOS 14+, Swift and just.

- `just build` compiles and signs the app without opening a window.
- `just run` builds and opens myMovie. An already running instance may keep the old binary. Check for active exports and unsaved edits before restarting. Never interrupt an export to deploy a change.
- `just test` compiles the standalone test runner and creates `test/` if absent. Empty is the default. The suite makes temporary media and also checks any MOV, MP4 or M4V files directly in that directory. Keep tests independent of Desktop files, app preferences, and personal projects.

Run the build and tests after code changes. For UI changes, also exercise the affected workflow with disposable media. Report what you verified and any checks you could not run. The CLI suite does not exercise the SwiftUI window.

## Where to change things

- **Timeline and controls** live in `Editor.swift`. Keep UI state on the main actor. The working timeline in UserDefaults is separate from explicitly saved projects.
- **Project format and estimates** live in `Project.swift`. The Codable item and styling types live in `Movie.swift` and `Style.swift`. Preserve decoding of older projects with optional fields, defaults during decoding, or an explicit migration. Add round-trip and legacy checks in `Test.swift`.
- **Card appearance** goes through `renderCard` in `Style.swift` for both preview and export. Font discovery and filtering live in `Fonts.swift`. Check title and subtitle independently. Fades count toward total card duration.
- **Movie assembly** lives in `Movie.swift`. Preserve clip order, aspect ratio, orientation, and audio timing. Stage output beside the destination, validate it before publishing, and clean up only files created by the export. Check cancellation and incomplete files when editing this path.
- **Build inputs** are explicit in `justfile`. Add shared Swift sources to both compiler commands. Keep the app and test entry points separate.

## Before submitting

Add a regression check for fixes where practical. Update the README when changing setup, controls, or commands. Review `git diff --check` and the staged diff. Exclude footage, local project files, generated bundles, and personal paths. Summarize the change and test results in the pull request.
