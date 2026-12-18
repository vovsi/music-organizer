# Music Organizer

<img src="Support/AppIcon.png" width="128" alt="Music Organizer icon">

macOS app (13+) that tidies the tags of downloaded songs. English by default, Russian in Settings.

## Operations

Run top to bottom over every audio file in the chosen folder (mp3, m4a, flac, ogg, opus, wav, aiff, wma):

1. **Artist & title from file names.** Fills an empty artist tag (and an empty title) from `Artist - Title.ext`. Existing tags are kept. Port of `zzz_name_formatter`.
2. **One spelling per artist.** Groups spellings such as `10AGE` / `10age` / `10 age`, ignoring case, spaces, punctuation and diacritics. Transliteration (`Кино` = `Kino`) and near matches (typos) are optional. You review the groups before anything is written, and "feat." parts are kept.
3. **Genres to the allowed list.** Synonyms first, then the artist's other tracks, then MusicBrainz and Deezer. Unknown genres are removed and listed in the report. Port of `zzz_genre_formatter`. Genres, synonyms, keyword rules and ignored online tags can be edited in the Genres window. You can import or export them as `genres.txt`.
4. **Duplicate songs.** Off by default, because it deletes files. Finds copies of the same song in the checked top-level folders (`albums/` is unchecked by default): same artists, feat. included and in any order, and the same title, ignoring case, spaces, punctuation and `(2)` / `copy` suffixes in file names. Versions whose lengths differ by more than 3 s are kept apart. The best copy stays (lossless, FLAC/AIFF before WAV, then higher bitrate, then larger file); the others go to the Trash.
5. **Download covers.** For each song without an embedded cover, looks up the cover by artist and title (Deezer, then iTunes; the artist and title must match) and embeds it as the front cover. Existing covers are kept. Found covers are cached in `cover_cache.json`, cleared together with the genre cache.
6. **Folders for top artists.** Off by default, because it moves files. Counts tracks per artist, feat. included, in the checked top-level folders (`albums/` is unchecked by default). An artist with 15 or more tracks (configurable) gets a folder in `artists/`, and the tracks where they are the first top artist are moved there. Featured artists are added to the folder name, comma-separated (`artists/A, B, C/`). An existing `artists/` folder of the same artist is renamed. Emptied subfolders are removed.

The **Dry run** option shows what would change without writing anything. During a run you see the overall progress, the progress of each operation and its current step, the current file, the elapsed time and remaining time, counters, and a log you can filter. You can save the log as a report.

Settings and data are stored in `~/Library/Application Support/MusicOrganizer/` (`genres.json`, `genre_cache.json`, `cover_cache.json`).

## Updates

Every push to `main` runs `.github/workflows/release.yml`. The workflow tests and builds the app, then publishes the GitHub release `v1.0.<commit count>` with `MusicOrganizer.zip`. The app checks for a new release at launch and every 6 hours (you can turn this off in Settings → Updates) or when you click **Check Now**. It installs the update over itself and restarts.

## First install

Download `MusicOrganizer.zip` from [Releases](https://github.com/vovsi/music-organizer/releases), unzip it and move `Music Organizer.app` to `/Applications`. The app has an ad-hoc signature, not a Developer ID, so the first launch is blocked: open **System Settings → Privacy & Security → Open Anyway**, or run:

```bash
xattr -dr com.apple.quarantine "/Applications/Music Organizer.app"
```

Later updates are installed by the app itself and need no extra step.

## Build

```bash
scripts/build-app.sh
```

This produces `dist/Music Organizer.app` and `dist/MusicOrganizer.zip`. Tags are read and written with [TagLib](https://taglib.org) (`sbooth/CXXTagLib`).

The Command Line Tools have no SwiftUI macro plugins for the macOS 27 SDK, so the script then builds against the newest MacOSX26.x SDK. To run the tests with the Command Line Tools only:

```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk swift test -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
```
