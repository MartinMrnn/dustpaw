# How Dustpaw works

What it reads, how it decides, and what it can delete. For what it does, see the [README](../README.md).

Dustpaw decides what to show and what to protect. Mole does the scanning and the deleting. Dustpaw itself only moves things to the Trash, or asks an installer to remove or update a tool.

## Before a cleanup

- Nothing is cleaned without a report on screen and your confirmation. Caches are deleted for good. “AI and dev leftovers” and what is “Your call” go to the Trash.
- Tasks that need an admin password are skipped, and unknown places are never called safe.
- Large files and duplicates are shown at the end of a scan, but never cleaned from there: a click opens them in Files, where you choose them one by one. Their size is not in the total. A scan does not look for duplicates, so they have a size once Files has compared them.
- A report can be used once, within an hour. After that, you scan again.
- What you keep is protected first. If the list changed since the scan, the cleanup does not start.
- After an update, macOS asks about your folders again: it takes the new version for a new app.

## Cleaning only part of the list

`mo clean` cleans everything it finds, except the paths in `~/.config/mole/whitelist`, which it reads when it starts. For the time of a cleanup, Dustpaw writes there what must be kept, on top of your own rules (or Mole’s defaults), then puts your file back. Yours waits in `whitelist.before-dustpaw`. If the app is killed in the meantime, your file comes back the next time it opens. See `Shield.swift`.

## Where the numbers come from

- Before: the list of paths Mole writes at each scan, without the paths it counts twice.
- After: Mole’s own log of deletions, so what was really removed.
- The sorting by use and by risk is in `Report.swift` (`Category`).
- The reports of the past month are kept in `~/Library/Application Support/Dustpaw/reports.json`. Older ones are removed. Mole keeps its own log, which Dustpaw only reads.
- The last look at your files and apps (names, sizes, dates, and where a file comes from) is kept next to it, in `reading.json`, so that the page opens at once. It never leaves your Mac.
- The last answers of Check for updates (the newest version of each tool, and the day it was asked) are kept in `updates.json`.
- What each place weighed, once a day for the last 60 days it was read, is kept in `map.json`: ten or so names and sizes, to say what grew.
- **Files** reads nothing of its own: it puts together what the other pages read. Files under 1 MB are only counted in the hidden folders and the projects. macOS keeps the data of some apps to itself, and Apple’s own caches are left alone: neither is counted. See `Rooms.swift`.

## Where each page leads

The menu on the left opens every page, at its top. Below, what else leads there, and the way out. “Back” is the arrow in front of the path, ⌘[ or two fingers to the right.

- **Overview**: its button leads to Clean or Optimize when a report waits there. Done, Escape or ⌘E end Edit widgets.
- **Clean** and **Optimize**: also from ⌘1 and ⌘2, and Clean from the map of Files. Two lines of Clean lead to large files and duplicates in Files. Escape closes the open card first, then the report.
- **History**: a line with a report opens it. The line “Last cleanup” or “Last tune-up”, on their pages, opens the last one. On an older report, its button, Escape and Back lead to the page where you clicked.
- **Files**: the map leads to a place, then to blocks, then to a list. Some places lead to Clean, or to AI and dev. The search opens the list that holds what you chose.
- **AI and dev**: from a block to a list, or to the question about it. “Keep it” goes back. The ⓘ at the top opens a short tour of what piles up around a project, and of what changes when each thing goes. Once you have seen it to the end, it opens on its summary. All of it is made up: it reads, shows and removes nothing of yours. Close or Escape goes back, and the page behind it does not answer meanwhile.
- **Calendar**: from the year to a month, a day, then a list. ⌘← and ⌘→ open the one before and the one after.
- **Settings** and the **menu bar panel** close with Escape or a click outside. **Menu bar widgets** closes with Done or Escape, and the page behind it does not answer meanwhile.

Three rules hold everywhere. Inside a page, Back and ⌘↑ go up one level. From a page that another one led to, Back returns there, with the view it had. When what is open is deleted or gone, the page goes up to what is left. A test clicks its way through every page of blocks, there and back. See `BackView.swift` and `PathsTests.swift`.

## Settings

The gear at the bottom left, or ⌘, opens them. See `SettingsMenu.swift`.

- **Light**, **Dark** or **System**: System follows your Mac. The menu bar does the same. See `Look.swift`.
- **Show in menu bar** turns the second app below on or off.
- At the bottom, the version of Dustpaw, and the next one when there is one.

## New versions of Dustpaw

- Once a day, when you open Dustpaw or come back to it, it asks GitHub for the latest version of this repository. You can also ask in the settings. The request holds the name “Dustpaw” and nothing else: not your version, nor the one of macOS, nor your languages. As for any site, GitHub sees your internet address.
- It reads one thing in the answer: a version, three numbers. A new one puts a blue dot on the gear. Offline, or without an answer, the last one stays.
- **Update** does what you would do. With Homebrew: `brew update`, then `brew upgrade dustpaw`. With the script: it runs [install.sh](../install.sh) again, which also updates Mole when Homebrew did not install it. For a Dustpaw that is anywhere else, such as one you built, it only shows the page of the new version.
- It waits for the end of a scan, a cleanup, an update or a speed test. While it installs, you can’t start one.
- Then Dustpaw reads the version of the app on the disk. If it is the new one, it opens it and quits. If not, it says why, and the old one goes on.
- After an update, macOS can ask again for access to your folders. See `OwnUpdate.swift`.

## When nobody looks

Once its window has been covered, minimised or hidden for 2 minutes, Dustpaw stops asking Mole for the live figures. They start again as soon as you see the window, and the graphs with them. A scan, a cleanup, an update or a speed test goes on. See `Model.swift`.

## The menu bar

It is a second small app, inside Dustpaw.app. It reads macOS directly, without Mole, and only while its panel is open, or once a minute for the battery while it keeps your Mac awake.

- **Show in menu bar**, in the settings, turns it on or off. Turned on, macOS starts it at each login, from `~/Library/LaunchAgents/local.dustpaw.menu.plist`. Turned off, that file is deleted.
- **Quit** closes it until the next login.
- A figure turns amber, then red, as in Overview. Storage: 80% full, then 90% with less than 30 GB free. Battery: 20%, then 10%. Processor: 85 °C, then 100 °C. Memory: when macOS says it runs short.
- Turn it off before you uninstall Dustpaw, or that file stays. It does nothing on its own.

**Keep awake** stops the sleep that comes when nobody uses the Mac, as macOS's own `caffeinate` does. Click 1h, 2h, 5h or ∞, and the same one again to turn it off. The cat in the menu bar has its eyes open while it is on.

- The screen still turns off as usual. Downloads and long tasks go on.
- A laptop still sleeps when you close its lid, and any Mac does when you choose Sleep in the Apple menu.
- On battery, it stops at 10%, and a message under the cat says so until you click it. Below that, plug in your Mac to use it.
- It changes none of your energy settings and asks for no permission. It ends when you quit the menu bar, log out or restart.

The speed test runs macOS's own `networkQuality`, against Apple's servers, when you ask: download for 8 seconds, then upload for 8 seconds. When the connection comes from a phone, it stops at 100 MB in all. Download is green from 50 Mbps and amber from 10, upload from 20 and 5. The latency is the one to Apple's server, before the line is busy.

What the connection is good for:

| | Needs | From |
|---|---|---|
| Video calls | 4 Mbps each way, 150 ms | Zoom, 1080p |
| 4K streaming | 15 Mbps | Netflix |
| Gaming | 25 Mbps, 50 ms | Common advice for consoles |
| Going live | 8 Mbps of upload | Twitch, 1080p at 60 frames per second, with some room |
| Cloud gaming | 45 Mbps, 50 ms | GeForce NOW in 4K, that accepts up to 80 ms |
| Local AI | 200 Mbps | A 14 GB model in 10 minutes |

macOS does not tell 4G from 5G. Dustpaw does not read the name of your Wi-Fi.

## What the Files page reads

- Your home folder, hidden folders included, except `Library`, the Trash, and what is inside `node_modules` and `.git`. macOS asks you before Dustpaw can see Desktop, Documents, Downloads and the libraries of Photos, Music and TV, and nothing reads them until you have answered the welcome page. See `Welcome.swift`. The page names what it could not read.
- Dustpaw also weighs your projects, their builds, app data, caches and temporary folders. AI and dev shows the projects, the builds, and the temporary folders of AI tools. It leaves Apple’s own folders in `Library` alone: macOS would ask you about Music and TV. See `Pieces.swift`.
- A file is blue when it was changed, created and added to its folder more than 6 months ago, and macOS does not know of a time it was opened since. An app without a date is striped: nothing says whether you use it. So is a hidden file: only the app that put it there knows. See `FileBlocks.swift`.
- Where a file comes from is what macOS or a camera wrote in it: a screen recording, the site it was downloaded from, the model of the camera. Without that, it is in the block of its folder.
- Only files over 1 MB count. A list shows the 500 biggest of its block.
- Duplicates have the same content, compared in full, whatever their names.
- Files that stayed in iCloud are not downloaded. See `Files.swift`.
- Previews are drawn by macOS, which keeps small copies for itself, as it does for the Finder. A file that stayed in iCloud shows its icon: a preview would download it. See `Preview.swift`.
- Skills, agents and instructions are read from their Markdown file when you choose them, up to 200 KB. Pictures in them are never fetched, and a link opens your browser only when you click it. Connectors have no preview: their settings may hold keys. See `Markdown.swift`.

## How the Calendar picks a day

- It is the day something was added to its folder on this Mac, whatever the date its author gave it. An app is at the day of its last update. An update of macOS puts most apps back in the same minute: that day does not count for them, and Dustpaw goes by their own dates.
- What has left since is not there: macOS keeps no trace of it.
- Caches are left out: they come and go. So is what apps write in all the time, such as a database or a virtual disk: it has no day of its own.
- What a project holds counts with the project.
- When most of what you have came in one day, and next to nothing before, that day is called “The day this Mac was set up”. It is striped, and the other days keep their own scale. See `Days.swift`.

## What Check for updates asks, and whom

- Homebrew downloads its own list: no name leaves your Mac. npm, pnpm and pip are asked by themselves, with your settings. For uv and pipx, Dustpaw asks PyPI. For a version of Python, uv answers from its own list, offline. For Cargo, crates.io.
- Claude Code refreshes the shops of its plugins. A skill that is in a Git repository is compared with it, without your password: a private one says “Can’t tell”.
- The App Store is asked about the apps that come from it. Other apps are asked at the address they give for their own updates. The button opens the App Store or the app: Dustpaw doesn’t update apps itself.
- A tool that comes from a private address, or from a folder of yours, keeps its name on this Mac. It says “Can’t tell”, as do Bun, Go, and what left no note.
- pip and Cargo give you a command to copy: updating a library can break the others, and Cargo builds each tool on your Mac.
- The button then says whether all the page holds is up to date, and keeps the date of the last check. With updates, it turns blue: it updates the tools, or shows which apps have a newer version. The arrows next to it check again.
- Without an answer, the last one stays, with its date. See `Updates.swift`.

## What AI and dev reads, and when something turns blue

- A copy made by an AI tool is blue when everything in it is committed, all of it is in the main branch, no program works in it, and no conversation took place in it for 30 days: you may go back to that one. A merge that made one commit out of many counts too: Dustpaw compares the files.
- A project is finished when the same is true of all its branches, nothing is stashed, it has no other working copy, it is online, and nothing changed for 6 months.
- Build files are recognized by a `CACHEDIR.TAG`, or by the file next to them that makes them again, such as `package.json` or `Cargo.toml`. They are blue when no program works in the project.
- A temporary folder of Claude Code is blue when its conversation is over, no program works in it, and each project inside passes the test of a copy. Some of these folders only have a number: Claude Code writes in each conversation which one is its own, and Dustpaw reads that line.
- A tool is blue when it has not run for 90 days, or never in 30 days, and nothing needs it. A skill, when Claude Code has not used it for 90 days, or when its folder is gone. A connector, when its program is gone.
- A conversation is never blue: it is personal. What Dustpaw could not check is striped, never blue. See `Leftovers.swift`.
- Whether a program works in a folder comes from macOS: the folder each of your programs is in, the files it has open, its own file and the libraries it has loaded. A script that was started from another folder, such as `node ~/shop/server.js`, is not seen. See `InUse.swift`.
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

## What can go to the Trash

- Dustpaw always asks before it moves a project, a copy, build files, a temporary folder or a conversation, and says what goes, what stays and how to have it again. What was blue is checked again right after your answer. See `Dossier.swift`; the sentences are in `Removal.swift`.
- For a project or a copy that is not blue, the question names what would be lost: what is not committed or not pushed, on any branch or in a stash, and the files that Git leaves out. A project without Git history may be the only copy.
- A conversation needs its folder. The question says how many took place in there, by the folder each tool wrote down last. Their text stays, but the Claude app refuses to go on once a project is gone. It can make a copy again, as long as its branch is still there, and nothing says what Codex, Grok Build and Antigravity do: for these, Dustpaw says that you may not be able to continue.
- It also asks first for a file in a hidden folder.
- An app leaves alone: its settings stay. The ones that need your password, such as those from the App Store, are deleted in the Finder.
- Skills, agents and instruction files. When a skill is a link, only the link goes, and its folder stays. A plugin of Claude Code is deleted by Claude Code, after a question. Connectors and the other plugins belong to their tool, so you delete them there.
- Among command line tools: a program without an installer, after a question, a link whose program is gone, or a Go program. The others don’t go to the Trash: what installed them deletes them, or the page gives the command to copy.
- Claude Code and Codex conversations, but not one that is open in Claude Code. Grok Build and Antigravity keep an index of theirs, so you delete them there.
- If macOS refuses, nothing moves and Dustpaw says why. See `Trash.swift`.

From “AI and dev leftovers” in Clean, after Mole is done:

- What AI and dev shows in blue: copies made by AI tools, temporary folders left alone for a day, and build files of projects left alone for 7 days. Also the build files `mo purge` would offer, when nobody works in their project.
- Nothing is ticked for you: open a card to read why it can go, what changes, and to see each thing in the Finder. The last question before the clean says how many conversations took place in what goes to the Trash. What is not proven stays in “Your call”. Finished projects and conversations stay in AI and dev.
- Dustpaw reads them while Mole scans. Your projects are only read once you have let Dustpaw read your files: before that, macOS would ask in the middle of a scan.
- Each one is checked again just before the move, and files that exist only there stay where they are. See `YourCall.swift` and `Leftovers.swift`.

From “Your call” in Clean, after Mole is done:

- The data of Docker and OrbStack, Xcode archives and builds, iPhone simulators and backups, LM Studio models, pnpm packages, macOS installers, the working copies of AI agents, and the temporary folders of past conversations with work that exists nowhere else.
- Only from the folder each of them is known to use, never through a link. Anything else Mole reports has no checkbox.
- Dustpaw looks again just before the move: the app must be closed, and a working copy must not hold anything new. If Mole stops before the end, nothing moves.
- The space is free once you empty the Trash. See `YourCall.swift`.

## Building it yourself

You need Mole (`brew install mole`) and Apple’s Command Line Tools (`xcode-select --install`), with Swift 6.0 or later.

```bash
git clone https://github.com/MartinMrnn/dustpaw.git
cd dustpaw
./build.sh
open Dustpaw.app
```

Then drag `Dustpaw.app` into your Applications folder if you want to keep it.

## Running the tests

With the Command Line Tools alone:

```bash
CLT=/Library/Developer/CommandLineTools
SDKROOT=$CLT/SDKs/MacOSX26.sdk swift test -Xswiftc -plugin-path -Xswiftc $CLT/usr/lib/swift/host/plugins/testing
```

Set `DUSTPAW_MOLE=/path/to/a/script` to replace Mole with a fake one and try the app without deleting anything.

## Changing the cat

`Sources/Dustpaw/cat.html` is a self-contained page generated from `Avatar/`. `cat.js` links each state of the cat to what the app is doing. After a change:

```bash
git clone https://github.com/DominikScholz/open-bot-avatar /tmp/open-bot-avatar
Avatar/build.sh /tmp/open-bot-avatar /path/to/esbuild
```
