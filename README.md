# myMovie

Run `just` on macOS with Swift and just installed. Allow Desktop access if prompted.
The app reads 1920×1080 landscape MOV files from
`~/Desktop/July 25 2025 -July 25 2026 Videos`. The path is set in Movie.swift.

The first launch sorts by embedded recording time. Drag rows or use the arrows.
Select a row and use Add title to insert a silent card with centered text.
Select a card to edit or remove it. Sorting leaves cards in their current positions.
The timeline is saved in macOS preferences and restored when the source file list matches.

Export to a new MOV outside the input folder. Keep the app open until Finder reveals
the result. The movie plays at normal speed with audio at 1080p and 30 or 60 fps.
The source files remain untouched.

`just test` assembles the full timeline and exports a temporary four-second sample
with a title between excerpts of the last and first clips. It requires the source folder.

In Add title or Edit title, start with Classic, Postcard, Disco, Neon or Pop.
Presets replace styling while keeping the words and duration. Choose a font and size,
then pick text, effect and background colors. Gradient adds a second background color.
Long titles automatically shrink to fit. Save applies the preview to this card only.

Add an optional subtitle beneath the title. It defaults to the text color and a smaller
system font. Open the font selector to browse names in their own typefaces.
Search by name and select any combination of tags. A font must match every
selected tag. Clear resets both search and filters. Tags use macOS font traits
and family-name hints, with Other for unclassified faces.

Select Title or Subtitle under Format, or focus the corresponding text field.
Each line has its own font, size, text color, effect, and effect color.
Subtitle presets leave the title and card background alone. The background
and gradient apply to the whole card. Save before restarting the app.

## Project files

Add clips (Command-I) inserts selected videos after the selected row or at the end.
Remove clip only changes the timeline. Different frame sizes fit the 1080p frame
without cropping. Clips without embedded dates use file creation time when available.

Save (Command-S) or Save As (Shift-Command-S) writes a small .mymovie.json file
containing the ordered timeline, absolute video paths, dates, durations, frame rate
and styled title cards. Keep the source files alongside your workflow. Open project
(Command-O) restores the file. Select a missing clip and choose Replace to reconnect it.
The last working timeline also restores as an untitled copy on startup. Named project
files change only when you explicitly save them.

Double-click a title card or click its pencil button to edit it in place.

Set total card duration from 0.5 to 120 seconds in tenths of a second.
Fade in from black and fade out to black are independent (0.1–10 seconds each).
Both count toward the total. Leave at least 0.1 seconds fully visible.
Preview timing plays the card alone. Adjacent clips and audio remain unchanged.

The movie summary includes missing clips and counts fades within card duration.
File size uses 10.8 Mbps at 30 fps or 16.2 Mbps at 60 fps, measured from five
seconds each of the first, middle and last camera clips. Static cards and different
footage can change compression. The completed export shows its actual size.

Export writes a hidden temporary movie beside the destination and checks playback,
duration and expected tracks before publishing it. During export, Quit offers
Keep Exporting or Cancel Export and Quit. Cancellation removes the temporary
movie and generated cards. Forced termination can bypass cleanup.
