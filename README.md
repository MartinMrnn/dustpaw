<p align="center"><img src="icon.png" width="128" alt="Dustpaw’s icon: a fluffy blue cat"></p>
<h1 align="center">Dustpaw</h1>
<p align="center">Check your Mac, clean it, and see everything that fills it.<br>A native macOS app, on top of <a href="https://github.com/tw93/Mole">Mole</a>.</p>
<p align="center">
  <a href="https://github.com/MartinMrnn/dustpaw/releases"><img src="https://img.shields.io/github/v/release/MartinMrnn/dustpaw?label=version&amp;color=0969DA" alt="Version"></a>
  <a href="https://github.com/MartinMrnn/dustpaw/actions"><img src="https://img.shields.io/github/actions/workflow/status/MartinMrnn/dustpaw/build.yml?branch=main&amp;label=tests" alt="Tests"></a>
  <a href="#install"><img src="https://img.shields.io/badge/macOS-14.5%2B-0969DA?logo=apple&amp;logoColor=white" alt="macOS 14.5 or later"></a>
  <a href="#install"><img src="https://img.shields.io/badge/Apple%20silicon-M1%2B-0969DA" alt="Apple silicon"></a>
  <a href="Package.swift"><img src="https://img.shields.io/badge/Swift-6-0969DA?logo=swift&amp;logoColor=white" alt="Swift 6"></a>
  <a href="#install"><img src="https://img.shields.io/badge/Homebrew-tap-0969DA?logo=homebrew&amp;logoColor=white" alt="Homebrew"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0-0969DA" alt="License: GPL-3.0"></a>
</p>
<p align="center"><a href="#install">Install</a> · <a href="#safety">Safety</a> · <a href="docs/how-it-works.md">How it works</a> · <a href="CHANGELOG.md">What’s new</a></p>

## Overview

**The health of your Mac, on one screen.** Disk, memory, battery, temperature and processor, live. A score out of 100, and what lowers it. Seventeen widgets, in the layout you choose. One of them tests the speed of your connection: Wi-Fi, Ethernet or phone.

![The Overview: a health score of 96, and widgets for the disk, the battery, the memory and the processor](docs/dashboard.png)

## Clean

**A full scan in 1 to 4 minutes.** Caches, logs, build files, old installers. A scan changes nothing.

![A scan: 14.2 GB found so far, and the files turn around the cat](docs/scanning.png)

**Then a report, sorted by risk.** Safe to delete, has a side effect, or your call. You choose what goes, down to a single file.

**What AI and dev tools left behind.** Drafts of past conversations, finished copies of your projects, old build files. Each one is checked first, and goes to the Trash.

**Large files and duplicates, one click away.** The end of the report leads to them in Files, where you choose them one by one.

![A report: 9.06 GB safe to delete, 7.15 GB with a side effect, 7 GB of AI and dev leftovers, what is your call, and the way to large files and duplicates](docs/report.png)

## Optimize

**Small fixes for macOS, each one explained.** Settings left by old tools, hidden files on USB drives, blank icons in the Finder.

![The optimize report: what can be improved, and what is already in good shape](docs/optimize.png)

## History

**Your scans, cleanups and tune-ups of the past month.** Each line has the icon of its page, and its report opens again, just as it was that day.

![History: past scans, cleanups and fixes, with their dates and what they freed](docs/history.png)

## Files

**Your disk, seen from above.** Each place takes the room it weighs, hidden folders included. Blue is what you haven’t opened for 6 months. Large files and duplicates each have their own view.

![Files: the places of a Mac as blocks, with what was not opened for 6 months in blue](docs/files.png)

## AI and dev

**Everything your AI tools and your code put on your Mac.** Projects, command line tools, languages, conversations, skills and connectors. Dustpaw tells what Claude Code, Codex, Grok Build and Antigravity added, and what is no longer used.

![AI and dev: projects, command line tools, languages, conversations and skills, with what is no longer used in blue](docs/dev.png)

**Copies of your projects.** AI tools work in copies, and leave them behind. See what can go, what it changes for your project and its conversations, and how much space you get back.

![Claude Code made 14 copies of shop-app: 23.3 GB can go, 198 MB stays](docs/copies.png)

**A tour of what can go.** The ⓘ shows, with a made-up project, what piles up around it, and what stays, comes back or is lost when each thing goes.

**Skills and agents.** Read them in the app, laid out as a page.

![A skill opened in Dustpaw, with its titles, its lists and its table](docs/skill.png)

**Updates.** Command line tools, languages, plugins and apps: Dustpaw looks for new versions when you ask, and updates most tools itself.

## Calendar

**What arrived on your Mac, day by day.** Apps, downloads, films, and what your AI tools made. Each day opens on a summary, with the time and the size of everything.

![December in the Calendar: a square for each day, and the logo of the AI tool that filled it](docs/calendar.png)

## Menu bar

**What matters, without opening the app.** The free storage, the memory, the temperature, the battery, and the speed of your connection: download, upload, latency, and what it is good for, from video calls to local AI. What needs you turns amber, then red. A click opens what is behind a widget: the apps that use the memory or the processor, the health of the battery, the disks to eject. One click also keeps your Mac awake, for 1, 2 or 5 hours, or until you turn it off. It is there if you say yes, and takes 10 to 30 MB of memory.

**Your widgets, in your order.** In the settings, "Menu bar widgets" shows the panel next to what it can hold. Drag in the network, the battery of your mouse and headphones, a black screen and a quiet keyboard to wipe them, or a button that turns the screen off. Drag out what you do not need.

![The menu bar panel: a speed test under way, the network opened with its last 90 seconds, and a panel arranged by hand, with a mouse and a disk that need attention and a Mac kept awake for 2 hours](docs/menu-bar.png)

## The cat

**It shows the state of your Mac.** A disk almost full, a scan under way, a cleanup done.

| | | |
| --- | --- | --- |
| ![Your disk is almost full](docs/cat-worried.png) | ![Scanning your caches](docs/cat-busy.png) | ![9.06 GB freed](docs/cat-happy.png) |

## Install

You need a Mac with Apple silicon and macOS 14.5 or later.

### With Homebrew

```bash
brew tap MartinMrnn/dustpaw https://github.com/MartinMrnn/dustpaw
brew install MartinMrnn/dustpaw/dustpaw
ln -sf "$(brew --prefix dustpaw)/Dustpaw.app" /Applications/
open /Applications/Dustpaw.app
```

[Homebrew](https://brew.sh) builds it on your Mac in a few minutes, and installs Mole with it.

### Without Homebrew

```bash
curl -fsSL https://raw.githubusercontent.com/MartinMrnn/dustpaw/main/install.sh | bash
open ~/Applications/Dustpaw.app
```

No administrator password. [The script](install.sh) puts Dustpaw, already built, in `~/Applications`. It then runs [Mole’s own installer](https://github.com/tw93/Mole#quick-start), which puts Mole in `~/.local/bin`. If Homebrew already installed Mole, it stays as it is.

Dustpaw is not notarized by Apple. A Mac managed by a company can refuse to open it.

### New versions

A blue dot on the gear says there is one. **Update**, in the settings, installs it the way you installed Dustpaw, then opens Dustpaw again. You can also do it in a terminal: `brew upgrade dustpaw`, or the `curl` line again, which updates Mole too. Then quit Dustpaw and open it again.

## Safety

- **You decide.** Nothing is cleaned before you have seen the list and said yes.
- **Your files only go to the Trash.** Caches are deleted for good, and a command line tool is removed by what installed it.
- **No admin password.** A task that needs one is skipped.
- **When in doubt, it says so.** A place it doesn’t know is never called safe.
- **No account, no tracking.** Once a day, Dustpaw asks GitHub for the number of its latest version, and says nothing about you or your Mac. Otherwise it goes online only when you check for updates, install one, or test your connection. Checking sends the names of your tools to the sites they come from, and your country to the App Store. Nothing else.

Like any cleaner, use it at your own risk, and keep a backup. Every rule is written down in [How it works](docs/how-it-works.md).

## Credits

- [Mole](https://github.com/tw93/Mole) by tw93 does the real work (GPL-3.0). Dustpaw runs the `mo` command you installed and contains none of its code. **Dustpaw is an independent project, not affiliated with or endorsed by Mole.**
- The cat and its engine come from [Open Bot Avatar](https://github.com/DominikScholz/open-bot-avatar) by Dominik Scholz (MIT, notice included in `cat.html`).
- The icons are [Hairline Icons](https://github.com/Hairline-UI/hairline-icons) by Hairline UI (MIT, notice included in `Icons.swift`).

*Screenshots use made-up data.*

## License

[GPL-3.0](LICENSE)
