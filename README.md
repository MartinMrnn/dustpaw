<p align="center"><img src="icon.png" width="112" alt="Dustpaw icon: a blue fluffy cat"></p>
<h1 align="center">Dustpaw</h1>
<p align="center">See how your Mac is doing, clean it up safely, and let a fluffy blue cat tell you when it’s all clean.<br>
A small native macOS app on top of <a href="https://github.com/tw93/Mole">Mole</a>.</p>

![The dashboard: health score, age of the Mac, disk, battery, memory by app, disk by category, temperature, processor and uptime](docs/dashboard.png)

*Screenshots use made-up data.*

## What it does

### Shows your Mac’s health at a glance

The age of your Mac, its disk, battery, memory, temperature and processor, live, on one screen. Point at the health score to see what takes points away, and what to do about it.

### Lets you choose what you see

**Edit widgets** (⌘E) opens a library next to the Overview, sorted by category. Drop a widget where you want it: the ones under it step aside, and an empty place stays empty. Click the red mark to take one out, or pull a corner to change its size. There are sixteen, such as your network, what fills your disk, and your busiest processes. **Restore default** brings back the first layout.

![Editing the Overview: a widget dragged from the library, and the one that gives way to it](docs/widgets.png)

### Checks everything in one click

**Run a full checkup** goes through Clean, then Optimize: your caches first, your system next. In the menu, a small ring next to each one fills as it goes, then turns into a check. The cat tells you what it found. Nothing changes until you decide.

A scan takes 1 to 4 minutes. What it finds turns around the cat, and the ring fills as Mole goes from one part of your Mac to the next.

![A scan: the files found so far turn around the cat, in a ring that is half full](docs/scanning.png)

### Tells you what is safe to delete

A scan changes nothing. It ends with a report sorted by risk, in plain words:

- **Safe to delete**: caches and logs your Mac rebuilds on its own.
- **Has a side effect**: fine to delete, but you should know what happens next.
- **Your call**: things only you can judge, like Docker data or the working copies of an AI agent. They never go on their own, and only to the Trash.

Each card says what it holds and fills up with its weight. Open one to see its files.

![The report: what is safe to delete, what has a side effect, and what is your call](docs/report.png)

### Cleans only what you check

Only “Safe to delete” is checked at first. Pick a whole card, or single files inside it. Before you include something from “Your call”, Dustpaw tells you what you would lose. You confirm, it cleans, and it shows what was really removed, what is in the Trash and what was kept. If something could not be deleted, or if you stop halfway, it says so.

![An open card: one browser cache is left out](docs/pick.png)

During a cleanup, the cat eats a file once Mole’s log says it is gone, not before.

![A cleanup: the cat swallows a file, the others wait their turn around it](docs/cleaning.png)

![After a cleanup: what was cleaned, what is in the Trash and what was kept](docs/cleaned.png)

Click **Done** when you have read it: the cat is ready for the next scan, and one line leads back to the last cleanup.

### Tunes macOS

It looks for small fixes, such as hidden files left on your USB drives or settings left by old tools, and explains each one before you apply them. If the Finder shows blank or wrong icons, **Refresh** repairs its previews.

![The optimize report: what can be improved, what is already fine, what to run only if you need it, and what was skipped](docs/optimize.png)

### Shows what is on your Mac

**Files** is a place to look around, not a scan. It shows your Mac from above: what the Finder shows, and what stays hidden. The bigger the place, the more space it takes. Blue is what you have not opened for 6 months. Each place keeps its spot from one day to the next. Next to it, you read what it is, who puts things there, whether you can remove them, and how much it grew since the last time.

![Files: seven places and a door in what the Finder shows, six in what stays hidden, and Movies, that grew by 20 GB in ten days](docs/files.png)

Click a place to go inside: your videos, documents, photos and music are in blocks, that open by camera, by site or by folder, then as a list. Grey is still in use, and stripes mean that nobody can tell. Move over a block to see what it holds. The arrows and Return work too. To go back, use the arrow in front of the path, ⌘[, or two fingers to the right on the trackpad: the page follows them. In a list, pick a file to see a preview, when it was created, changed and opened, then open it, show it in the Finder, or move it to the Trash (⌘⌫). Press the space bar to see it bigger, as in the Finder. **Undo** brings the last one back.

**Large** keeps the files of 100 MB or more, wherever they are, in blocks by type. **Duplicates** does the same with the files that are there more than once: a block weighs what the extra copies take, and the last copy always stays.

A place with a dashed edge is a door: what it holds is listed on another page, **AI and dev** or **Clean**, and the arrow at the top left brings you back. **Find anything** looks for a file, an app, a project, a tool or a conversation by its name, and opens the list it is in.

### Shows when things arrived

**Calendar** shows what is still on your Mac, by the day it arrived. Click a month, then a day, to read what came that day: a sentence first, such as “Mostly 12 apps”, then the apps that were added or updated, your films and downloads, and what your AI tools made, each with its name, its hour and its size. Point at a day to read the sentence without opening it. A logo marks the days when one of them brought most of it. The two arrows on top (⌘← and ⌘→) go to the year, the month or the day before and after.

![December in the Calendar: a square for each day, with what is no longer used in blue, and three days filled by Claude Code](docs/calendar.png)

### Shows what your AI tools left behind

**AI and dev** puts your projects, your command line tools, the languages your code needs, your conversations with AI tools, and your skills and connectors in five blocks. Point at one, or at a part of it, to read what it is. Blue is no longer used, grey is still in use, and stripes mean that nobody can tell. **Added by** cuts the same page another way: what Claude Code, Codex, Grok Build (once called Cursor) and Antigravity put there, what is yours, and what left no trace of an AI. While Dustpaw reads, each type already has its place, and shows “Reading…” until its size is known. Choose a skill, an agent or a file of instructions to see its text, laid out as a page. A click, or Space, opens all of it.

![AI and dev: projects, command line tools, languages, conversations, and skills and connectors, with what is no longer used in blue](docs/dev.png)

AI tools like to work in copies of a project, and leave them there. When you open something blue, one page tells you all there is to know before you decide: when it came, why it can go, what goes, what stays, and how much space you get back. Notes and settings that exist only in a copy, such as `.env`, stay where they are. Dustpaw looks at each copy again just before it moves it to the Trash, and **Undo** brings everything back.

![Claude Code made 14 copies of shop-app: three dates, two proofs, what goes, what stays, and the free space before and after](docs/copies.png)

The rest opens on a list. A command line tool says what it does, when it last ran, how much it weighs and what needs it. Update or remove a tool in one click, or all the ones that need it at once. If it needs an administrator password, Dustpaw gives you the command to copy. A language shows each of its versions, what installed it and what counts on it: updates stay in the same series, from Python 3.13.11 to 3.13.12, never to 3.14. A conversation comes with its project, date and size, and is never called unused. A project shows what is not committed or pushed yet. An orange dot marks a skill that exists in two versions, or instructions too long to be followed closely.

### Remembers

Past scans and cleanups stay in the history. Click one to read its report again, just as it was that day.

### Has a cat

| | |
| --- | --- |
| ![Worried: your disk is almost full](docs/cat-worried.png) | ![Three dots on the Overview while it works](docs/cat-busy.png) |
| ![Happy after a cleanup](docs/cat-happy.png) | ![Asleep while monitoring is paused](docs/cat-asleep.png) |

## Install

You need a Mac with Apple silicon (M1 or later), macOS 14.5 or later, and [Homebrew](https://brew.sh). Paste this in the Terminal:

```bash
brew tap MartinMrnn/dustpaw https://github.com/MartinMrnn/dustpaw
brew install MartinMrnn/dustpaw/dustpaw
ln -sf "$(brew --prefix dustpaw)/Dustpaw.app" /Applications/
open /Applications/Dustpaw.app
```

It installs [Mole](https://github.com/tw93/Mole) too, builds Dustpaw on your Mac in a few minutes, and adds it to your Applications. To update it later: `brew upgrade dustpaw`.

The first time, a few pages show what Dustpaw does, then says why macOS asks its questions: one each for Desktop, Documents and Downloads, and for Photos and Music if you use them. **Not now** works too. After an update, macOS asks again: it takes the new version for a new app. Dustpaw tells you so first, on one page.

![The welcome: the cat next to your files, sorted by place, with dots that say which page this is](docs/welcome.png)

<details>
<summary>Building it yourself</summary>

You need Mole (`brew install mole`) and Apple’s Command Line Tools (`xcode-select --install`), with Swift 6.0 or later.

```bash
git clone https://github.com/MartinMrnn/dustpaw.git
cd dustpaw
./build.sh
open Dustpaw.app
```

Then drag `Dustpaw.app` into your Applications folder if you want to keep it.

</details>

## How it stays safe

- **Nothing is cleaned without a report on screen and your confirmation.** Caches are deleted for good. What is “Your call” goes to the Trash.
- **No admin password.** Tasks that need one are skipped.
- **Unknown places are never called safe.**
- **A report can be used once, within an hour.** After that, you scan again.
- **What you keep is protected first.** If the list changed since the scan, the cleanup does not start.
- **Files, projects and copies only go to the Trash,** when you ask. They stay there until you empty it. A command line tool or a plugin is deleted by what installed it, and Dustpaw tells you before you confirm.
- **No account, no tracking.** Dustpaw goes online only when you check for updates, or update a tool. It sends the names of your tools to the sites they come from, and your country to the App Store. Nothing else.

Dustpaw decides what to show and what to protect. Mole does the scanning and the deleting. Dustpaw itself only moves things to the Trash, or asks an installer to remove or update a tool. Like any cleaner, use it at your own risk and keep a backup.

## How it works

<details>
<summary>Cleaning only part of the list</summary>

`mo clean` cleans everything it finds, except the paths in `~/.config/mole/whitelist`, which it reads when it starts. For the time of a cleanup, Dustpaw writes there what must be kept, on top of your own rules (or Mole’s defaults), then puts your file back. Yours waits in `whitelist.before-dustpaw`. If the app is killed in the meantime, your file comes back the next time it opens. See `Shield.swift`.

</details>

<details>
<summary>Where the numbers come from</summary>

- Before: the list of paths Mole writes at each scan, without the paths it counts twice.
- After: Mole’s own log of deletions, so what was really removed.
- The sorting by use and by risk is in `Report.swift` (`Category`).
- The last 20 reports are kept in `~/Library/Application Support/Dustpaw/reports.json`.
- The last look at your files and apps (names, sizes, dates, and where a file comes from) is kept next to it, in `reading.json`, so that the page opens at once. It never leaves your Mac.
- The last answers of Check for updates (the newest version of each tool, and the day it was asked) are kept in `updates.json`.
- What each place weighed, once a day for the last 60 days it was read, is kept in `map.json`: ten or so names and sizes, to say what grew.
- **Files** reads nothing of its own: it puts together what the other pages read. Files under 1 MB are only counted in the hidden folders and the projects. macOS keeps the data of some apps to itself, and Apple’s own caches are left alone: neither is counted. See `Rooms.swift`.

</details>

<details>
<summary>What the Files page reads</summary>

- Your home folder, hidden folders included, except `Library`, the Trash, and what is inside `node_modules` and `.git`. macOS asks you before Dustpaw can see Desktop, Documents, Downloads and the libraries of Photos, Music and TV, and nothing reads them until you have answered the welcome page. See `Welcome.swift`. The page names what it could not read.
- Dustpaw also weighs your projects, their builds, app data, caches and temporary folders. AI and dev shows the projects, the builds, and the temporary folders of AI tools. It leaves Apple’s own folders in `Library` alone: macOS would ask you about Music and TV. See `Pieces.swift`.
- A file is blue when it was changed, created and added to its folder more than 6 months ago, and macOS does not know of a time it was opened since. An app without a date is striped: nothing says whether you use it. So is a hidden file: only the app that put it there knows. See `FileBlocks.swift`.
- Where a file comes from is what macOS or a camera wrote in it: a screen recording, the site it was downloaded from, the model of the camera. Without that, it is in the block of its folder.
- Only files over 1 MB count. A list shows the 500 biggest of its block.
- Duplicates have the same content, compared in full, whatever their names.
- Files that stayed in iCloud are not downloaded. See `Files.swift`.
- Previews are drawn by macOS, which keeps small copies for itself, as it does for the Finder. A file that stayed in iCloud shows its icon: a preview would download it. See `Preview.swift`.
- Skills, agents and instructions are read from their Markdown file when you choose them, up to 200 KB. Pictures in them are never fetched, and a link opens your browser only when you click it. Connectors have no preview: their settings may hold keys. See `Markdown.swift`.

</details>

<details>
<summary>How the Calendar picks a day</summary>

- It is the day something was added to its folder on this Mac, whatever the date its author gave it. An app is at the day of its last update. An update of macOS puts most apps back in the same minute: that day does not count for them, and Dustpaw goes by their own dates.
- What has left since is not there: macOS keeps no trace of it.
- Caches are left out: they come and go. So is what apps write in all the time, such as a database or a virtual disk: it has no day of its own.
- What a project holds counts with the project.
- When most of what you have came in one day, and next to nothing before, that day is called “The day this Mac was set up”. It is striped, and the other days keep their own scale. See `Days.swift`.

</details>

<details>
<summary>What Check for updates asks, and whom</summary>

- Homebrew downloads its own list: no name leaves your Mac. npm, pnpm and pip are asked by themselves, with your settings. For uv and pipx, Dustpaw asks PyPI. For a version of Python, uv answers from its own list, offline. For Cargo, crates.io.
- Claude Code refreshes the shops of its plugins. A skill that is in a Git repository is compared with it, without your password: a private one says “Can’t tell”.
- The App Store is asked about the apps that come from it. Other apps are asked at the address they give for their own updates. The button opens the App Store or the app: Dustpaw doesn’t update apps itself.
- A tool that comes from a private address, or from a folder of yours, keeps its name on this Mac. It says “Can’t tell”, as do Bun, Go, and what left no note.
- pip and Cargo give you a command to copy: updating a library can break the others, and Cargo builds each tool on your Mac.
- Without an answer, the last one stays, with its date. See `Updates.swift`.

</details>

<details>
<summary>What AI and dev reads, and when something turns blue</summary>

- A copy made by an AI tool is blue when everything in it is committed, all of it is in the main branch, and no program works in it. A merge that made one commit out of many counts too: Dustpaw compares the files.
- A project is finished when the same is true of all its branches, nothing is stashed, it has no other working copy, it is online, and nothing changed for 6 months.
- Build files are recognized by a `CACHEDIR.TAG`, or by the file next to them that makes them again, such as `package.json` or `Cargo.toml`. They are blue when no program works in the project.
- A temporary folder of Claude Code is blue when its conversation is over, no program works in it, and each project inside passes the test of a copy.
- A tool is blue when it has not run for 90 days, or never in 30 days, and nothing needs it. A skill, when Claude Code has not used it for 90 days, or when its folder is gone. A connector, when its program is gone.
- A conversation is never blue: it is personal. What Dustpaw could not check is striped, never blue. See `Leftovers.swift`.
- Whether a program works in a folder comes from macOS: the folder each of your programs is in, and the files it has open. See `InUse.swift`.
- Files that Git leaves out and that no tool makes again are listed by name, never opened, and never moved.
- Who put something there comes from its folder, then the signature of its commits, then the commands that Claude Code ran, such as `brew install` or `git worktree add`. From your conversations, Dustpaw keeps only the names of these tools and folders, and the dates. Without a proof, the page says “No trace of an AI”. See `Owner.swift`.
- Four tools: Claude Code (and the Claude app), Codex, Grok Build and Antigravity. The conversations and settings of others, such as GitHub Copilot, are not read.
- Their skills, plugins, agents, rules and settings, in your home folder and at the root of each project. The skills that come with a tool share one line.
- The connectors of your Claude account are kept online. Dustpaw shows the ones your last session had, with its date, and the ones Claude Code connected to before. It can’t see your chats on claude.ai or ChatGPT.
- Connector settings often hold keys. Dustpaw keeps the name, the site or the program, and how many private values there are. The rest is never shown or kept. See `Toolbox.swift`.
- Only Claude Code counts how often a skill is used, in a file its docs don’t describe. If that changes, the dates go away and the rest stays.
- Command line reads the folders and the notes that each installer leaves. It runs an installer only when you click Check for updates, or confirm an update or a removal. It doesn’t open their settings, which can hold keys. “Last used” is the date macOS keeps when a program is run by its name: a script started with `node file.js` leaves none, and neither do libraries. See `Programs.swift`.
- Languages lists Python, Node.js, Rust, Swift, Go, Ruby, Java and PHP, installed by Homebrew, uv, pyenv, rustup, nvm, fnm, rbenv, mise, asdf, SDKMAN or a download. A version is kept while an environment, a tool or a file such as `.python-version` or `.nvmrc` asks for it. Otherwise it turns blue after 90 days without running, or 30 if it never did. The block comes once your home folder has been read: before that, nobody knows what counts on a version. The Python and the Swift that come with Apple’s developer tools are not listed: git, Homebrew and many scripts count on those tools. See `Languages.swift`.
- To remove a tool, Dustpaw starts what installed it (Homebrew, npm, pnpm, Bun, uv, pipx, Cargo, rustup for a version of Rust, or Claude Code for its plugins), one at a time. The tool doesn’t go to the Trash: you can install it again. It is called gone once it has left the disk, and if something fails, you read the message. What another tool needs stays. For pip and `rustup`, which can take more than one tool away, you get the command to copy. See `Installers.swift`.
- A tool that came with a script, such as `curl … | bash`, is in no list, unlike what npm, uv or Homebrew installs. It is under “By hand”, with the name of the developer who signed it, if there is one. Dustpaw can’t see its updates: unless it updates itself, run its install command again.
- To update one, the same installer does it, and the version is read again from the disk. A big step, such as from 1 to 2, waits until you have opened what is new. Then it goes with the others, that day or later.
- The conversations these tools keep in your home folder. Each tool has its own format, and an update can change it: the page then names the tool it could not read, and still shows the others. See `Conversations.swift`.
- The repos up to six folders deep in your home folder, and the ones your conversations took place in, wherever they are.
- The details of a project say where an AI tool left a trace: in its last 1,000 commits, in a conversation that took place in it, or in a file such as `CLAUDE.md`, `AGENTS.md` or `.cursor`. A tool that signs nothing and leaves no file can’t be seen, and Claude Code deletes its conversations after 30 days unless you change that.
- What Antigravity and Claude made in `~/.gemini/antigravity/scratch` and `~/Library/Application Support/Claude/scratch-workspaces`, with or without Git. Without Git, the date is the one of the last file that changed, outside `node_modules`.
- Changes and commits to push come from Git, on your Mac only: nothing is fetched, so “to push” compares with the last time you did.
- The settings of a repo can make Git run commands. Dustpaw looks at them first, and leaves such a repo as “Unknown”. See `Repos.swift`.
- The lists stay in memory. The few files Dustpaw keeps on your Mac are in “Where the numbers come from”.

</details>

<details>
<summary>What can go to the Trash</summary>

- Dustpaw always asks before it moves copies, finished projects, build files or temporary folders, and checks each one again right after your answer. See `Dossier.swift`.
- It also asks first for a file in a hidden folder, and for a repo that holds something not committed or not pushed, on any branch or in a stash. A project without Git history may be the only copy, so it asks too.
- An app leaves alone: its settings stay. The ones that need your password, such as those from the App Store, are deleted in the Finder.
- Skills, agents and instruction files. When a skill is a link, only the link goes, and its folder stays. A plugin of Claude Code is deleted by Claude Code, after a question. Connectors and the other plugins belong to their tool, so you delete them there.
- Among command line tools: a program without an installer, after a question, a link whose program is gone, or a Go program. The others don’t go to the Trash: what installed them deletes them, or the page gives the command to copy.
- Claude Code and Codex conversations, but not one that is open in Claude Code. Grok Build and Antigravity keep an index of theirs, so you delete them there.
- If macOS refuses, nothing moves and Dustpaw says why. See `Trash.swift`.

From “Your call” in Clean, after Mole is done:

- The data of Docker and OrbStack, Xcode archives and builds, iPhone simulators and backups, LM Studio models, pnpm packages, macOS installers, the working copies of AI agents, and the build files `mo purge` would offer: projects left alone for 7 days.
- Only from the folder each of them is known to use, never through a link. Anything else Mole reports has no checkbox.
- Dustpaw looks again just before the move: the app must be closed, and a working copy must not hold anything new. If Mole stops before the end, nothing moves.
- The space is free once you empty the Trash. See `YourCall.swift`.

</details>

<details>
<summary>Running the tests</summary>

With the Command Line Tools alone:

```bash
CLT=/Library/Developer/CommandLineTools
SDKROOT=$CLT/SDKs/MacOSX26.sdk swift test -Xswiftc -plugin-path -Xswiftc $CLT/usr/lib/swift/host/plugins/testing
```

Set `DUSTPAW_MOLE=/path/to/a/script` to replace Mole with a fake one and try the app without deleting anything.

</details>

<details>
<summary>Changing the cat</summary>

`Sources/Dustpaw/cat.html` is a self-contained page generated from `Avatar/`. `cat.js` links each state of the cat to what the app is doing. After a change:

```bash
git clone https://github.com/DominikScholz/open-bot-avatar /tmp/open-bot-avatar
Avatar/build.sh /tmp/open-bot-avatar /path/to/esbuild
```

</details>

## Credits

- [Mole](https://github.com/tw93/Mole) by tw93 does the real work (GPL-3.0). Dustpaw runs the `mo` command you installed and contains none of its code. **Dustpaw is an independent project, not affiliated with or endorsed by Mole.**
- The cat and its engine come from [Open Bot Avatar](https://github.com/DominikScholz/open-bot-avatar) by Dominik Scholz (MIT, notice included in `cat.html`).
- The icons are [Hairline Icons](https://github.com/Hairline-UI/hairline-icons) by Hairline UI (MIT, notice included in `Icons.swift`).

## License

[GPL-3.0](LICENSE)
