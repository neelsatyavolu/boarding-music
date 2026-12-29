# Boarding Music

A Mac and Windows app that plays airline boarding music and safety videos, for flight simmers and anyone who misses the cabin.

![Boarding Music on a Mac](docs/mac.png)

## Get it

**Mac** (macOS 14 or later, Apple silicon or Intel): download [`BoardingMusic-Mac.dmg`](https://github.com/neelsatyavolu/boarding-music/releases/latest/download/BoardingMusic-Mac.dmg), open it and drag Boarding Music to Applications. It is signed and notarized. New versions install by themselves when you quit; **Boarding Music > Check for Updates…** looks right away.

**Windows** (10 or 11, 64-bit):

1. Download `BoardingMusic.zip` from [Releases](../../releases/latest) and unzip it somewhere you can write to, such as Documents.
2. Open `BoardingMusic.exe`. Windows may warn that the app is unsigned: choose **More info**, then **Run anyway**.

No account needed on either.

The download contains no music or video. Each clip comes from YouTube the first time you play it, and is kept after that (on Windows in the app's folder, on a Mac in `~/Library/Application Support/Boarding Music`). The first play also fetches the tools that do this (about 100 MB, once).

## Using it

- **Boarding music:** click a logo to play that airline. It loops until you stop it. 72 of the 92 airlines have a suggested track.
- **Safety videos:** click a logo to watch. 85 airlines have one. A double-click fills the screen, as does F11 on Windows.
- **Packs** play one clip after another. A long music track moves on after five minutes.
- **Fade out** takes 8 seconds, for pushback.
- **Change track** or **Change video** searches YouTube for a different one. Greyed-out airlines open the same search.
- Shortcuts: Space play or pause, Ctrl+F (Cmd+F on a Mac) search, Esc back. On a Mac the media keys work too.

## Where the packs come from

| Pack | Source |
| --- | --- |
| Traveller favourites | Airlines named in at least two of: [One Mile at a Time](https://onemileatatime.com/guides/airline-boarding-music/), [Simple Flying](https://simpleflying.com/5-airlines-with-notable-boarding-music/), [BudgetAir](https://www.budgetair.com/en_us/blog/beautiful-airline-boarding-music), [Travolution](https://www.travolution.com/news/travel-sectors/air/guest-post-which-airline-has-the-best-boarding-music/), [Infinite Flight forum](https://community.infiniteflight.com/t/the-best-airline-boarding-music/395085) |
| One Mile at a Time's 13 | [That ranking](https://onemileatatime.com/guides/airline-boarding-music/), in order |
| Most played on YouTube, Most watched | View counts of the clips I found, December 2026 |
| Songs you already know, Air New Zealand's greatest hits | My picks |
| One Mile at a Time's picks | [Its safety video list](https://onemileatatime.com/hawaiian-safety-video), leaving out Corendon |

On Windows you can change them by editing `packs.json` and `airlines.json` next to the app.

## If a download fails

YouTube sometimes limits a connection for a while. The app retries twice, then says so; waiting is the only fix. If YouTube changes something, the app fetches the newest yt-dlp by itself.

## Build and test

Both apps read the same `airlines.json`, `packs.json` and `logos`.

**Windows:** the C# compiler included in Windows is enough.

- `build.ps1` makes `dist\BoardingMusic.exe`.
- `check.ps1` builds, runs the tests on made-up clips without using the network, and draws the window into `shots`.
- `dist\BoardingMusic.exe --check-youtube result.txt` does one real search and two real downloads.

**Mac:** Swift 6 or later, from the `mac` folder.

- `./bundle.sh` makes `dist/Boarding Music.app`, signed for this Mac only.
- `swift test` runs the tests on made-up clips. `BOARDING_REAL=<empty folder> swift test --filter RealYouTube` does a real search and two real downloads.
- `./release.sh` signs, notarizes and publishes a version (maintainer only).

## Licence

The code is [MIT](LICENSE). Airline names and logos belong to the airlines, and music and videos to their owners; none of them are covered by that licence, and this project is not connected to any airline. Downloading from YouTube may be against its terms where you live, so that choice is yours.

Uses [yt-dlp](https://github.com/yt-dlp/yt-dlp), [FFmpeg](https://ffmpeg.org) and [Deno](https://deno.com), each downloaded from its own release page. The Mac app updates with [Sparkle](https://sparkle-project.org).
