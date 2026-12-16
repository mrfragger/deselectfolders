# deselectfolders

A macOS menu bar utility for Finder power users. Select a mix of files and
folders in List View, then use a global hotkey to deselect just the folders,
or select files with specific extensions — useful when you want to
copy/move only files without manually Cmd-clicking every folder out of
your selection. Copy to clipboard filenames with or without their file sizes and optionally sorted. Copy to clipboard filenames of media with their durations and optionally sorted. Folders can show a recursive file count and be sorted by it.

## Shortcuts

- `⌃⇧↑` — Deselect folders from current selection
- `⌃⇧↓` — Select files matching configured extensions (default: jpg, pdf)
- `⌃⇧←` — Invert Selection 
- `⌃⇧→` — Zip Selected Folders (no hidden MacOS files) .DS_Store,  __MACOSX*
- `⌃⇧C` — Copy Filenames + Sizes + Folder File Count + Media Durations  

Menu only:

- Write Selected Folders to Finder Comments — puts media duration and/or file count in the Comments column so Finder can sort by it. Folders only: selected files are never written to. Replaces existing comments on the selected folders. Comments are kept in `.DS_Store`; the copy on the folder itself is removed.
- Clear Selected Folders Finder Comments — empties the comments on the selected folders

Edit the extension list from the menu bar icon → "Edit Extensions & Output Replace…"

The same window has three find/replace rows that trim the Copy Filenames output (case-sensitive, applied top to bottom). `*` matches any text on a line: as little as possible, or the rest of the line when it ends the search. `^` as the first character means start of line, and `$` as the last character means end of line. For example:

| Find | Replace with |
| --- | --- |
| `Quran Arabic - (` | |
| `) Verse by Verse*` | |

turns `26h 29m Quran Arabic - (Arif Abdullah Al-Ashi) Verse by Verse`
into `26h 29m Arif Abdullah Al-Ashi`.

scripts to copy to clipboard to paste into Terminal
System Info (copy) = report opens in TextEdit

![](images/menu.jpg)

![](images/example.jpg)

![](images/comments.jpg)

download dmg from releases

```bash
xattr -d com.apple.quarantine /Applications/deselectfolders.app
```

Grant Accessibility access when prompted
(System Settings → Privacy & Security → Accessibility).
zip folder wants access to control Finder
```bash
zip -r dir.zip . -x "*.DS_Store" -x "*__MACOSX*"

zip -r -q "$zipfile" "$folder" \
   -x "*.DS_Store" \
   -x "*/.DS_Store" \
   -x "*/__MACOSX/*" \
   -x "__MACOSX/*" \
   -x "*/._*" \
   -x "._*" \
   -x "*/.AppleDouble/*" \
   -x "*/.Spotlight-V100/*" \
   -x "*/.Trashes/*" \
   -x "*/.fseventsd/*" \
   -x "*/.TemporaryItems/*" \
   -x "*/.localized" \
   -x "*/.VolumeIcon.icns" \
   -x "*/Icon?"
```

## Requirements to Build and Install

- macOS 11+
- Accessibility permission (prompted on first use)
- [librsvg] for building the app icon: `brew install librsvg`

```bash
chmod +x build.sh
./build.sh
```

building dmg, if accessibility permission issue arise
```bash
tccutil reset Accessibility com.mrfragger.deselectfolders ; tccutil reset AppleEvents com.mrfragger.deselectfolders ; ./build.sh
```

Uses the macOS Accessibility API (`AXUIElement`) to inspect Finder's
List View outline, check which rows are selected, and identify folders
(via disclosure triangle) or file extensions (via filename), then
updates the selection. Hotkeys are registered globally via Carbon's
`RegisterEventHotKey`.
