# Balcony: source code and notes

Balcony is an iPhone movie app written in SwiftUI. It needs iOS 18 or later and uses Apple's Liquid Glass look on iOS 26 and later. The code is about 5,150 lines in 19 Swift files, and it uses only Apple's own frameworks. It was last built with Xcode 26.6.

## Open, run and install

1. Open `Balcony.xcodeproj` in Xcode.
2. Pick a simulator or your iPhone at the top of the window.
3. Press Run.

Signing is automatic and set to your own team. On another Mac or Apple account, pick the team under Signing & Capabilities. If Xcode says the bundle identifier is taken, change `com.yezirworks.balcony` to something else.

An install signed with a free Apple account works for 7 days. Press Run again to renew it. Don't delete the app first, because that also deletes its profiles and downloads.

New files placed in the `Balcony` folder join the project by themselves.

## What is where

| File | What it does |
|---|---|
| `App/BalconyApp.swift` | App start, the five tabs, moving between pages, short messages |
| `Core/Models.swift` | Reads the add-on format: manifests, lists, film details, streams, subtitles |
| `Core/AddonClient.swift` | All requests to add-ons, and tidying up pasted links |
| `Core/FreeFilms.swift` | The built-in "Free films" add-on |
| `Core/Mirrors.swift` | Finds the fastest archive.org server for a film |
| `Core/Subtitles.swift` | Reads .srt and .vtt files |
| `Stores/Stores.swift` | Settings, add-ons, finding ways to watch, profiles, saved titles, progress |
| `Stores/Downloads.swift` | Downloads (they go on in the background) and your own video files |
| `Player/PlayerModel.swift` | Playback: start, resume, skip, subtitles, next episode |
| `Player/PlayerScreen.swift` | Player controls and menus, and the YouTube screen |
| `Player/WarmUp.swift` | Loads a film early so it starts faster |
| `Design/Theme.swift` | Spacing, type sizes, glass, backgrounds, buttons |
| `Design/RemoteImage.swift` | Loads, shrinks and keeps pictures |
| `Screens/Home.swift` | Banner and rows |
| `Screens/Browse.swift` | Discover, lists, genres, search |
| `Screens/Title.swift` | Film and series pages, episodes, ways to watch |
| `Screens/Shelves.swift` | Library, calendar, history, downloads |
| `Screens/You.swift` | Add-ons, profile, settings, welcome screen |
| `Screens/Components.swift` | Posters, rows, cards and other shared pieces |
| `Resources/free-films.json` | The 122 free films |
| `Resources/included-addons.json` | The add-ons that come with the app (each manifest is stored as base64) |

## Add-ons

An add-on is a web address with a `manifest.json`. The app then asks it for `/catalog/`, `/meta/`, `/stream/` and `/subtitles/` as JSON.

- **Included:** Cinemeta, Free films, Streaming Catalogs, WatchHub, OpenSubtitles v3, Public Domain Movies, YouTube.
- **Read from a stream:** `url`, `ytId`, `externalUrl`, `iosUrl`, `subtitles`, and the file name, size and headers in `behaviorHints`.
- **Not read:** add-on lists (`addon_catalog`), the TV guide fields, `bingeGroup` and the `adult` flag.

## What it plays

- **Plays:** MP4, M4V, MOV, HLS (.m3u8), YouTube in YouTube's own player, and your own videos from the Files app.
- **Doesn't play:** MKV, AVI and WebM. The iPhone's built-in video engine can't open them.

## Where things are kept on the iPhone

- **Add-ons, profiles, saved titles and progress:** small JSON files in Application Support, folder `Balcony`.
- **Settings:** UserDefaults.
- **Downloaded films:** the Documents folder, which the Files app shows as "Balcony".

## The design rules you set

- SF Pro everywhere, an 8-point grid and one type scale.
- A full-bleed banner, big rounded posters, a numbered Top 10, and a glass tab bar with search on its own.
- Glass on everything, with light taken from the film on screen.
- No yellow and no colourful gradients. Settings pages use a black and platinum gradient.

## What was tested

- **On simulated iPhones (17, 17 Pro, 17 Pro Max, SE):** add-ons, search, playback, subtitles, resume, downloads, offline playback, your own files and rotation.
- **On your iPhone 15 (iOS 27.2.1):** it installs and opens.
- **Not tested yet:** playback and downloads on a real iPhone, picture in picture, AirPlay, large text sizes, and an add-on running on your Mac.

## Suggested but not built

- A second player engine for MKV, AVI and WebM
- Add-on lists, a TV guide, the next episode from the same source, and an 18+ notice
- Your own video library from a Jellyfin server
- Films and shows from official YouTube channels

## Extras

- **Icon:** the drawing behind the app icon.
- **Film list:** the scripts that built the free film list, with their data. They need `ffprobe`.
- **Testing:** the test helper and scripts. Their paths point to the original workspace and to `Developer/Balcony` on your Mac, so change those before running them.
- **Screenshots:** the app on simulated iPhones.

The app itself needs nothing from this folder.
