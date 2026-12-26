<p align="center"><img src="icon.png" width="128" alt="Dustpaw’s icon: a fluffy blue cat"></p>
<h1 align="center">Dustpaw</h1>
<p align="center"><b>Your Mac is full. The cat is hungry.</b></p>
<p align="center">See what fills your Mac, and clear out what you no longer need.<br>A native macOS app, on top of <a href="https://github.com/tw93/Mole">Mole</a>.</p>
<p align="center"><a href="#install">Install</a> · <a href="#safe-by-design">Safety</a> · <a href="docs/how-it-works.md">How it works</a> · <a href="CHANGELOG.md">What’s new</a></p>

![The blue cat in the middle of a ring of files: 4.4 GB freed](docs/cleaning.png)

## Your AI tools leave a mess

Copies of your projects, tools installed for a single command, months of conversations. Dustpaw finds what **Claude Code**, **Codex**, **Grok Build** and **Antigravity** left on your Mac, and shows what is no longer used.

![AI and dev: projects, command line tools, languages, conversations and skills, with what is no longer used in blue](docs/dev.png)

Then it makes the case. **Keep the `.env`. Lose the other 23 GB.**

![Claude Code made 14 copies of shop-app: 23.3 GB can go, 198 MB stays](docs/copies.png)

## Your Mac on one page

Every place at its real weight, hidden folders included. **Blue is what you haven’t opened in 6 months.** Large files and duplicates are one click away.

![Files: the places of a Mac as blocks, with what was not opened for 6 months in blue](docs/files.png)

## Where did those 20 GB come from?

The Calendar knows. What arrived, on which day, and which AI tool brought it.

![December in the Calendar: a square for each day, and the logo of the AI tool that filled it](docs/calendar.png)

## Clean without holding your breath

No mysterious “junk”. Everything has a name, a size and a verdict: **safe to delete**, **has a side effect**, or **your call**. Nothing goes until you say so.

![A report: 9.06 GB safe to delete, 7.15 GB with a side effect, and what is your call](docs/report.png)

## One look, and you know

Health, disk, memory, battery, temperature. Sixteen live widgets, arranged your way.

![The Overview: a health score of 96, and widgets for the disk, the battery, the memory and the processor](docs/dashboard.png)

## And also

- **Updates**: your command line tools, languages, plugins and apps, checked when you ask.
- **Skills and agents**: read what your AI tools read, beautifully laid out.
- **Optimize**: small fixes for macOS, each one explained first.
- **Undo**: changed your mind? It comes back from the Trash.

## Meet the cat

It eats your caches, worries when your disk fills up, and naps when you pause it.

| | |
| --- | --- |
| ![Worried](docs/cat-worried.png) | ![Busy](docs/cat-busy.png) |
| ![Happy](docs/cat-happy.png) | ![Asleep](docs/cat-asleep.png) |

## Install

You need a Mac with Apple silicon, macOS 14.5 or later, and [Homebrew](https://brew.sh).

```bash
brew tap MartinMrnn/dustpaw https://github.com/MartinMrnn/dustpaw
brew install MartinMrnn/dustpaw/dustpaw
ln -sf "$(brew --prefix dustpaw)/Dustpaw.app" /Applications/
open /Applications/Dustpaw.app
```

Homebrew builds it on your Mac in a few minutes, and installs Mole with it. To update: `brew upgrade dustpaw`.

## Safe by design

- **You decide.** Nothing is cleaned before you have seen the list and said yes.
- **Your files only go to the Trash.** Caches are deleted for good, and a command line tool is removed by what installed it.
- **No admin password.** A task that needs one is skipped.
- **When in doubt, it says so.** A place it doesn’t know is never called safe.
- **No account, no tracking.** Dustpaw goes online only when you check for updates, or update a tool. It then sends the names of your tools to the sites they come from, and your country to the App Store. Nothing else.

Like any cleaner, use it at your own risk, and keep a backup. Every rule is written down in [How it works](docs/how-it-works.md).

## Credits

- [Mole](https://github.com/tw93/Mole) by tw93 does the real work (GPL-3.0). Dustpaw runs the `mo` command you installed and contains none of its code. **Dustpaw is an independent project, not affiliated with or endorsed by Mole.**
- The cat and its engine come from [Open Bot Avatar](https://github.com/DominikScholz/open-bot-avatar) by Dominik Scholz (MIT, notice included in `cat.html`).
- The icons are [Hairline Icons](https://github.com/Hairline-UI/hairline-icons) by Hairline UI (MIT, notice included in `Icons.swift`).

*Screenshots use made-up data.*

## License

[GPL-3.0](LICENSE)
