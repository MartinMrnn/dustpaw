# Changelog

## 1.17.0 · 2026-12-31 · Know before you delete

### ✨ Features
- A short animated tour in **AI and dev**, behind the ⓘ: what piles up around a project, why it is there, and what stays, comes back or is lost when each thing goes (#193)
- **Show Welcome**, in the Dustpaw menu, plays the welcome again. It does not ask about your folders, and brings you back to the page you were on (#192)

### 🎨 Improvements
- Light and dark change at the click, from the button you clicked. The cat no longer hops first (#190)
- Before anything from **AI and dev** goes, Dustpaw says what changes for the project and its conversations, and what comes back. A copy with a conversation from the last 30 days is no longer suggested, and a program that runs from a folder now counts as using it (#191)

## 1.16.0 · 2026-12-30 · a way back from everywhere

- **Overview: what the uptime counts**: the widget and the health score now say “since last restart”. Sleep and an empty battery do not count as a restart, and pointing at the figure says so (#185)
- **Every path leads somewhere, and back**: some blocks opened an empty page, played the opening again and stayed there, or left no way back, for example Photos in **Files > Large**. When what you opened is gone, the page now goes up to what is left. Back returns to the page you came from, with the view it had, also from an older report (#183)
- **An app to quit first**: when Docker is open, **Quit Docker** asks it to close, and the question about its files comes by itself as soon as it has. The same goes for OrbStack, Xcode, Simulator, and an open app you delete in Files. Dustpaw never forces an app to quit (#184)

## 1.15.0 · 2026-12-28 · your own menu bar

- **Menu bar: choose its widgets**: in the settings, **Menu bar widgets** shows the panel next to what it can hold. Drag in what you want, drag out what you do not need, in the order you like. Four are new: **Network**, **Devices** for the battery of your mouse and headphones, **Wipe** for a black screen and a quiet keyboard while you clean them, and **Screen off**. A click on a widget opens what is behind it: the apps that use the memory or the processor, the health of the battery, the disks to eject. **Keep awake** always stays (#176)
- **Settings**: a gear at the bottom left, or ⌘, opens them: Light, Dark or System, and **Show in menu bar**. It takes the place of the pause button. The live figures now rest on their own once the window has been out of sight for 2 minutes, and start again when you come back (#175)
- **New versions of Dustpaw**: a blue dot on the gear says there is one. **Update** installs it the way you installed Dustpaw, with Homebrew or with the `curl` line, then opens Dustpaw again. Once a day, Dustpaw asks GitHub for the number of its latest version, and says nothing about you or your Mac (#177)
- **Files: App data opens again**: most of its categories opened on an empty list. What **AI and dev** already lists is now a door to it, so each thing is on one page only (#174)

## 1.14.0 · 2026-12-28 · dark mode

- **Dark mode**: Dustpaw follows the look of your Mac, or the one you choose in **Dustpaw > Appearance**: System, Light or Dark. The cat hops, and the new look spreads from its paws. Every page has it, and so does the menu bar (#167)
- **Keep your Mac awake**: from the menu bar, for 1, 2 or 5 hours, or until you turn it off. The row says how long is left, and the cat opens its eyes. The screen still turns off, and a closed lid still puts a laptop to sleep. On battery, it stops at 10% and tells you (#168)
- **Clean: your large files and duplicates**: a scan now ends with **Your files**, two lines that open the right list in Files. You choose them there, so they are not in the total, and the way back leads to the same report (#166)
- **Clean: the button gives the whole amount**: it counts everything you ticked, also what goes to the Trash. It says **Free**, **Clean** or **Move to Trash**, depending on what happens, and the confirmation gives the same amount (#165)

## 1.13.0 · 2026-12-27 · install without Homebrew

- **Install without Homebrew**: one line in Terminal installs Dustpaw and Mole in your home folder, without an administrator password. The same line updates both. Homebrew still works as before (#159)
- **Files opens at once**: the page has its shape from the first moment, in **All files**, **Large** and **Duplicates**, and nothing moves when the figures come in (#157)
- **History: which run is which**: each line has the icon of its page, Clean or Optimize. An orange sign follows only when a run was partial or stopped (#158)
- **History keeps one month**: older reports of Dustpaw are removed. Mole’s own log stays as it is, and its older lines are no longer shown (#158)

## 1.12.0 · 2026-12-27 · Dustpaw in the menu bar

- **Dustpaw in the menu bar**: click the cat’s head to see your free storage, your memory, the temperature of the processor, the battery and the speed of your connection. Click **Memory** to see which apps use the most. It takes about 12 MB of memory and reads nothing while it is closed. The first welcome offers it. If you already have Dustpaw, choose **Show in menu bar** in the Dustpaw menu (#152)
- **Speed test**: download, then upload, for 8 seconds each, with the latency and the server. It says what your connection is good for, from video calls to 4K streaming, cloud gaming and local AI, and what is missing for the rest. It knows Wi-Fi from a cable or a phone, where it stops at 100 MB. It is in the menu bar, and in Overview once you add its widget (#151, #152)
- **Colours that say how it goes**: a figure turns orange, then red, when it needs you, in Overview and in the menu bar. Temperature now does it too, and the battery warns you at 20% instead of 10% (#152)
- **Welcome after an update**: the cat, the text, the list and the buttons now share the same line, in every size of window (#150)

## 1.11.0 · 2026-12-27 · Optimize has its own look

- **Optimize: one slider per setting**: the cat now stands above 19 sliders, one for each setting. During a check, a setting that is fine goes on the line, and one that can be improved stays off the line, in blue. The blue ones join the others when you apply the improvements. Point at a slider to read its name. Clean keeps its ring (#143)

## 1.10.0 · 2026-12-27 · what AI tools left behind

- **Clean: what AI and dev tools left behind**: the report has a new part, **AI and dev leftovers**. It holds the temporary folders of conversations that are over, the copies of projects whose work is all in the main branch, and the build files of projects left alone for 7 days. Nothing is ticked for you, each thing is checked again just before it moves, and it goes to the Trash (#142)
- **Clean: why it can go, and what changes**: open any card of the report to read it. A button on each line shows the file or the folder in the Finder. Work that exists nowhere else stays in **Your call**, as **Unsaved drafts** (#142)
- **AI and dev: temporary folders have a name**: a folder of Claude Code that only had a number now shows the title of its conversation, and turns blue when it is over (#142)
- **Know when everything is up to date**: **Check for updates** says **Up to date** when there is nothing newer, then keeps the date of the last check. When there are updates, it turns blue: it updates your tools, or shows which apps have a newer version. It is now on Files too (#145)

## 1.9.0 · 2026-12-27 · easier to find your way

- **Files and Map are now one page**: Files opens on the places of your Mac, such as Applications or Downloads, and Map leaves the menu. The details of a place show as soon as you point at it. **Large** keeps the files of 100 MB or more, wherever they are, and **Duplicates** is one list for the whole Mac, by type. What another page already lists is a door to it, with a dashed edge. **Find anything** now also finds your projects, tools and conversations (#99, #108, #117, #122, #123)
- **Calendar: a day says what happened**: it starts with one sentence, such as “Mostly 12 apps”, then lists what came by type, each thing with its name, its hour and its size. Point at a day to read the sentence without opening it (#132)
- **A welcome**: the first time, six short pages show what Dustpaw does, and say why macOS is about to ask for your folders. Your folders are not read before you answer. If you come from 1.8, you see them once too. After an update, one page tells you when macOS has to ask again (#100, #115, #121)
- **Go back in one move**: with the arrow in front of the path, two fingers to the right on the trackpad, or ⌘[. The page follows your fingers (#98, #105)
- **AI and dev: the languages on your Mac**: Python, Node.js, Rust, Swift, Go, Ruby, Java and PHP, with a line for each version. It says what installed it, when it last ran and what needs it. Updates stay in the same series, from Python 3.13.11 to 3.13.12, never to 3.14 (#128)
- **AI and dev: read a skill without opening it**: choose a skill, an agent or a file of instructions to see its text, laid out as a page. A click, or the space bar, opens all of it (#137)
- **AI and dev: each block says what it is**: point at one to read it in one sentence. A tool that came with a script has its own group, **By hand**, and its signature says who made it (#109, #127)
- **Updates, only where there are some**: **Check for updates** shows only on the pages that have something to update. Once you have opened what is new in a big step, it joins the others, for one click on **Update** (#106)
- **What lowers the health score**: point at the score to read what takes points away, and what to do about it. Orange is on the way to a limit, and red is past it (#107, #116)
- **Old now means 6 months**: a file or an app is blue when you have not opened it for 6 months, instead of a year. Any file also says when it was created, changed and last opened (#105, #116)
- **You see what is still being read**: each part of a page has its place from the start, in grey, and the sizes fill in as they come (#133)
- **Apps keep their real date**: an update of macOS no longer makes the apps that were already there seem to arrive that day (#131)
- **Blocks have their whole outline**: it is no longer cut at the edges of the page, and the cat stays in the same place (#97)

## 1.8.0 · 2026-12-26 · see what you no longer need

- **Files, in blocks that open**: one page takes the place of Apps, Large files, Old files and Duplicates. The bigger a block, the more space it takes. Blue is what you have not opened for a year, or what is there **Twice**. Click a block to go inside: your videos open by camera, by site or by folder, down to the list with its previews (#83)
- **AI and dev: what is left, and who left it**: Projects, Command line, Conversations and Toolbox are now four blocks on one page, and blue is what is no longer used. When an AI tool left copies of a project behind, one page says when they came, why they can go, what goes, what stays and how much space you get back. A file that exists only there, such as `.env`, stays where it is, and **Undo** brings the copies back (#84)
- **Calendar, a new page**: what is still on your Mac, by the day it arrived. Go from the year to a month, then to a day. A logo marks the days when an AI tool brought at least half of it (#85)
- **Map, a new page**: your Mac in two blocks, what the Finder shows and what stays hidden. Each room keeps its place, and says what it is, who puts things there, whether you can remove them and how much it grew. **Find on the map** looks for anything by its name (#88)
- **Remove a tool without the Terminal**: Dustpaw asks what installed it, such as Homebrew, npm or uv, to delete it. You first see all that goes, and what stays because something needs it. A tool removed this way doesn’t go to the Trash (#86)
- **Check for updates, and update**: Dustpaw looks for new versions of your tools and apps, only when you ask. It sends the names of your tools to the sites they come from, and your country to the App Store. Small updates go together, and a big step goes alone, after you have opened what is new. For an app, the button opens the App Store or the app (#87)
- **The pages open at once**: Dustpaw remembers its last look at your files, on your Mac only. TypeScript files are no longer counted as videos, and Dustpaw leaves alone the folders that made macOS ask about Music and TV (#82)

## 1.7.2 · 2026-12-24 · lighter on your Mac

- **Dustpaw is faster and lighter**: in the Clean report, a card with hundreds of files opens almost at once, where it could freeze the window, and resizing the window stutters much less. The lists follow the arrow keys better. The Overview uses about half as much of the processor when nothing happens, and Dustpaw rests while its window is hidden. Nothing changes in how it looks (#77)

## 1.7.1 · 2026-12-24 · see your whole disk

- **Disk by category shows the whole disk**: each part is a tile as big as the room it takes, next to what is free. Point at a tile for its size, its share of the disk and what it holds (#72)
- **A new first Overview**: Disk by category takes the place of Memory, which stays in the library. It reads your files only once you click **See your files**. Memory by app now says how much memory your Mac has, and what share an app takes when you point at it. If you arranged your Overview, it stays (#74)
- **Optimize no longer offers the same fixes after every run**: the ones that need an admin password go straight to Skipped, and the file previews have their own **Refresh** button, only if you need it (#62)
- **Reports belong in History**: an old report opens as it was that day, and can no longer be mixed up with a new one. Once you have read a report, Clean and Optimize start fresh, with one line about the last time (#64)
- **The rings of a full checkup no longer cut the selected line** in the menu (#63)
- **A shorter README**: the paragraph about downloading the app is gone (#65)

## 1.7.0 · 2026-12-23 · look before you delete

- **A preview of your files**: in Large files, Old files and Duplicates, the details now start with a small picture of the file. Click it or press the space bar to see it bigger, as in the Finder. A file that stayed in iCloud is not downloaded: it shows its icon (#52)
- **Command line, a new page in the AI group**: the tools without a window that you or your AI installed, with what each one does, when it last ran, how much it weighs and what needs it. The page gives the command that deletes it. In Projects, a new line says how much of a project is downloaded libraries (#53)
- **Dustpaw installs with Homebrew**: paste a few lines, and use `brew upgrade dustpaw` later. It needs Apple silicon and macOS 14.5 or later, and now builds with Swift 6.0 (#54)
- **The cat no longer jumps between pages**: it doesn’t slide or flash huge any more, and the ring around it waits until the cards are gone (#49)
- **A full checkup you can follow**: the button now says **Run a full checkup**, and a ring next to Clean, then Optimize, fills in the menu. On the lists, the trash icon is now away from the scroll bar (#50)
- **With AI replaces Made by AI**: in Projects, it now keeps every project where an AI tool left a trace, and the details say which. The Toolbox also shows the connectors and skills of your Claude account, the extensions of the Claude app, and the plugins of the four tools (#51)

## 1.6.0 · 2026-12-23 · your AI toolbox

- **Toolbox, a new page in the AI group**: everything made for your AI tools in one list, with skills, plugins, connectors (MCP servers), agents and instruction files. Logos say which of Claude Code, Codex, Grok Build and Antigravity use each one. An orange dot marks what is worth a look, such as two versions of the same skill, or one not used for 90 days. The keys in connector settings are never shown. Cursor now has its new name, Grok Build (#40, #44)
- **Repos becomes Projects**: your Git repos, and next to them what Antigravity and Claude made in hidden folders. A project without Git history may be the only copy: Dustpaw says so, and asks before it goes to the Trash (#45)
- **Pages open with a soft fade**: the cat no longer crosses the window between the Overview, Clean and Optimize (#38)
- **Dustpaw builds with Swift 6.2**: older Command Line Tools stopped on an error. Each change is now checked with that version (#37)
- **The README shows the real logos** of browsers and apps in its pictures (#39)

## 1.5.0 · 2026-12-23 · see what goes, and choose it

- **Clean and Optimize have a new look**: what Dustpaw finds is on cards, with icons and the logos of your apps, instead of long lists. Each thing is called what it is: a cache, logs, a list (#28)
- **The cat works in front of you**: during a scan, what Mole finds turns around it, and the ring fills as Mole goes from one part of your Mac to the next. During a cleanup, it eats a file once that file is really deleted. If something stops or fails, it does not celebrate. With **Reduce motion**, nothing flies and nothing is missing (#32)
- **Choose file by file**: open a card to see its files, each with a checkbox. The confirmation lists everything that goes. A cleanup that stops halfway ends with what was cleaned and what was not. Your past reports still open, but going back to an older version may lose them (#30)
- **“Your call” can go too**: tick Docker data, the working copies of an AI agent or build files, and Dustpaw first tells you what you would lose. They go to the Trash, and are not counted as freed until you empty it (#31)
- **Move a line to the Trash from Files and AI**: the icon on the line, the red button in the details, or ⌘⌫. **Undo** stays for 10 seconds. The last copy of a duplicate always stays. Checkup now comes first in the sidebar (#27)

## 1.4.2 · 2026-12-23 · widgets where you want them

- **Free placement**: a widget stays where you drop it, even under an empty place. Only the ones under it step aside, and taking one out moves nothing else. If you arranged your Overview, it opens as you left it. The library is now sorted by category, Performance, Storage, Connections and This Mac, and scrolls when it is long (#24)

## 1.4.1 · 2026-12-23 · widgets that follow your hand

- **Better widgets**: the red mark now works on its whole surface. Pull a corner and the widget stretches with your pointer, with a blue area where it will land. The first layout shows what matters most: Mac age, disk, battery, memory by app, memory, temperature, processor and uptime. If you arranged yours, it stays, and **Restore default** shows the new one. Mac age explains how it is calculated, and Memory by app shows a column and an icon for each app (#21)

## 1.4.0 · 2026-12-23 · your own Overview

- **The Overview is now made of widgets**: **Edit widgets** (⌘E) opens a library on the left. Drag a widget in and the others make room, click the red mark to take one out, use its corner to change its size. There are sixteen, ten of them new: temperature, graphics, memory by app, disk activity, disk by category, apps by source, Mac age, Bluetooth, uptime and last cleanup. Your layout is kept, and **Restore default** brings back the first one (#3)

## 1.3.1 · 2026-12-23 · clearer words

- **The small texts say less, and say it clearly**: no more "nothing is changed" on every page, no more explanations of how the app works inside. A line is there when it tells you something: how long it takes, how many files, what to do next (#16)

## 1.3.0 · 2026-12-23 · see what your AI tools keep

- **An AI group in the sidebar**: your conversations from Claude Code, Codex, Cursor and Antigravity, with their project, date and size, and the Git repos of your home folder, with what is not committed or pushed yet. Open one where it belongs, or show it in the Finder. These pages only read: nothing leaves your Mac, and nothing is saved (#8)

## 1.2.0 · 2026-12-23 · see what is on your Mac

- **A Files group in the sidebar**: your apps, your 100 biggest files, what has not changed for 6 months, and the files you have more than once. Pick one to read its details, open it, or show it in the Finder. These pages only read: nothing is deleted from there, and files that stayed in iCloud are not downloaded (#7)

## 1.1.0 · 2026-12-23 · a familiar layout

- **A sidebar on the left**: Overview, then a Checkup group with Clean, Optimize and History, each on its own page. **Run a checkup** (⌘R) scans your caches, then your system, and the cat tells you what it found. The look is lighter, with new icons everywhere (#4)

## 1.0.1 · 2026-12-22 · honest cleanups

- **An incomplete cleanup no longer looks finished**: very large caches now get enough time to be deleted, and if something is left, the app says what and why (#2)

## 1.0.0 · 2026-12-22 · first public release

- **Live dashboard**: health score, processor, memory, disk, network, battery and busiest processes on one screen.
- **Clean**: a scan sorted by risk, in plain words. Only what you check is deleted, after you confirm.
- **Optimize**: small macOS fixes, each one explained before you apply it.
- **History**: past scans and cleanups, with their reports.
- **A blue cat** that tells you how your Mac is doing.
