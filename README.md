<img src="docs/icons/app-icon.png" width="128" alt="Launchduck icon" />

# Launchduck

![macOS](https://img.shields.io/badge/macOS-26%2B-black)

[![](https://img.shields.io/badge/한국어로%20보기-informational?style=flat)](README.ko.md)


## Hello!

**Launchduck** is a small macOS app that shows the scheduled jobs your Mac runs on its own, all on one screen.  
Ask an AI agent like Claude Code or Codex to "run this every morning", and it quietly registers a **launchd job** (a program that macOS starts at the time you set, defined by a settings file in `~/Library/LaunchAgents/`). A few weeks later you wonder: what did I actually register? When does it run? Did it fail last night? Until now, the answers were hidden in settings files and Terminal commands. Launchduck puts them in one window.

<img src="docs/screenshots/demo-en.gif" width="720" alt="Launchduck in action: the jobs are listed in project folders and a card is clicked to read its status, schedule, settings file and log; a job is switched off and on; the play button runs a job once and a new log line appears; the schedule is changed from 9:00 to 8:00 and saved; a job under Others is moved to My jobs from the right-click menu; and a job registered outside the app shows up in a new folder" />

- A native app built with Swift 6 and SwiftUI. No server, no background helper.
- Needs macOS 26 or later.
- Your job list and logs never leave your Mac. The only network use is checking for updates.


### Here's what you can do

- `See every job`: All your user jobs in one list, split into **My jobs** and **Others**. In My jobs, jobs with the same project name are grouped into folders you can fold.
- `See the details`: Status, schedule, description, the contents of the settings file, and the end of the log.
- `Turn on and off`: One switch. A job that is off does not run on its schedule.
- `Run it right now`: Start a job once, immediately. For an always-running job, the same button restarts it after a confirmation.
- `Change the schedule`: Edit the time and weekdays, or the interval in minutes or hours.
- `Add a note`: Click to edit the description and the project name. Only the app's own data changes; the job's settings file is left alone.
- `Stay up to date`: When something changes outside the app (a new job registered, a log written), the screen follows within a few seconds.

Registering and deleting jobs is not done in the app. Your AI agent registers jobs outside the app, and Launchduck shows them.


### When it comes in handy

- Not sure what your AI agent registered last week? ⮕ `Open the list. Every job has its schedule and a one-line description.`
- Wondering whether last night's job actually ran? ⮕ `Check the status pill and the end of the log.`
- Need a job to stop for a while, but don't want to delete it? ⮕ `Flip the switch off, and flip it back on later.`
- Want to check that a job works without waiting for its time? ⮕ `Press the run button.`
- Want a job to run at 8 instead of 9? ⮕ `Click the schedule text and change it. No settings file editing.`
- Too many jobs from different projects? ⮕ `Give them project names and they fold into folders.`


## Getting Started

### How do I install it?

1. Download the latest `Launchduck-<version>.dmg` from the [GitHub Releases](https://github.com/angar2/launchduck/releases) page.
2. Open the .dmg and drag Launchduck into your `Applications` folder.
3. Open Launchduck. The app is notarized by Apple, so the first time you open it, macOS shows a notice that Apple checked it for malicious software and found nothing. Click **Open**.

If a job's log file is inside your Desktop or Documents folder, macOS asks once for permission to read it. If you decline, only that job's log area stays empty.


### How do I update it?

Once installed, Launchduck checks for new versions on its own, once a day. When one is out, a window offers to download and install it for you.

- Want to check right now? ⮕ **Check for Updates…** in the `Launchduck` app menu


### How do I use it?

> The app's screen is in Korean for now. This guide shows each Korean label in quotes with its meaning next to it.

When you open the app, the jobs in `~/Library/LaunchAgents/` appear on the left.

1. **Two tabs at the top.** "내 작업" (My jobs) holds the jobs you manage with the app. "그 외" (Others) holds all the rest, view only. A job the app has no record of starts in Others.
2. **Move a job to My jobs.** Right-click a card on the left and choose "내 작업으로 옮기기" (Move to My jobs). The same item is in the "작업" (Jobs) menu in the menu bar. To move it back, choose "내 작업에서 빼기" (Remove from My jobs).
3. **Pick a job.** Click a card, and its details appear on the right. In My jobs, cards are grouped into project folders. Click a folder name to fold or unfold it.
4. **Read the details.** From the top: the job's `Label` (its unique name), the status pill, the project, the schedule, and the description. Below are the "설정" (Settings) card with the settings file contents and the "로그" (Log) card with the end of the log.
5. **Operate a My jobs job.**

| What you want | What to do |
|---|---|
| Turn it on or off | Flip the switch at the top right |
| Run it once now | Press the play button next to the switch (an always-running job shows a restart button instead, and asks for confirmation if it is running) |
| Change the schedule | Click the schedule text, then use the "일정 수정" (Edit schedule) window |
| Change the description | Click the description line and type |
| Change the project | Click the project chip and type (20 characters or fewer) |

The status pill shows one of five states: "꺼짐" (off), "실행 중 · PID" (running, with its process ID), "대기 중" (waiting for its next time), "완료됨" (finished, for a job that runs once at login), and "마지막 실행 실패 (종료 코드)" (the last run failed, with its exit code).

In the schedule window, "정해진 시각" (fixed time) takes a time and weekdays, and "일정 간격" (interval) takes a number of minutes or hours. The first time you change a job's schedule, the app copies its original settings file to a backup folder, and then rewrites only the schedule part.


## Connect your AI agent

The app reads each job's description, project, and tab (My jobs or Others) from a single file, `~/Library/Application Support/Launchduck/jobs.json`. If you have your AI agent add a line to this file whenever it registers a job, new jobs show up with a description, in the right project folder.

You decide which file the guide goes into. Pick the global instructions file your AI agent reads at the start of every task (for example `CLAUDE.md` or `AGENTS.md`), write its path where the prompt below says `<FILE PATH>`, and give the prompt to your AI agent. The agent adds the guide to that one file only.

````markdown
I have installed a Mac app called Launchduck. So that you (the AI agent) know about this app and can use it, please add a short Launchduck guide to this one file, and only this file: `<FILE PATH>`

## What Launchduck is
- It is an app that shows macOS launchd jobs (programs that run automatically on a schedule, defined by plists in `~/Library/LaunchAgents/`) on one screen, and lets me turn them on and off, change their schedules, and run them now.
- For each job, the app reads the description, project, and tab (mine/others) from `~/Library/Application Support/Launchduck/jobs.json`.

## jobs.json format and how to write it
{
  "version": 1,
  "jobs": {
    "<the plist's Label>": { "description": "one-line description", "project": "project name (20 characters or fewer)", "tab": "mine" }
  }
}
- Jobs with the same `project` are grouped into a folder in the app. Look at the existing names first and match the spelling.
- Right before writing, read the file again, change only that Label's entry, write to a temporary file, and replace the original by renaming. Leave other entries and fields you do not know as they are. If the file does not exist, create it. If the JSON is already broken, do not fix it, and tell me.
- Do not touch system jobs I did not ask you about. Even if you delete a job, do not delete its entry.

## What you should put in your instructions
1. One or two lines on what Launchduck is.
2. A behavior rule: whenever you create a new launchd job or its purpose changes, also write that job's entry in `jobs.json`.
3. A short summary of the format above and how to write it safely.

## How to add it
- Add it only to the file named above. Do not choose another file, and do not create or change any other instruction file or setting.
- Read that file first, and write the wording to fit its structure and style. Do not copy and paste this prompt as it is.
- If a Launchduck guide is already there, do not add a duplicate. Edit it. Keep it short, around 10 lines.
- After adding it, show me the exact lines you added and where.
````


## Good to Know

### Is it safe?

Yes. Launchduck never sends your jobs, settings, or logs anywhere.

- **Nothing leaves your Mac**: Your job list, settings files, and logs are never sent out.
- **The network is for updates only**: The app only asks the update server whether a newer version exists. Each check connects to GitHub, so GitHub can see your IP address and the app version.
- **It does not register or delete jobs**: Registering is your AI agent's job, and Launchduck has no way to delete a job.
- **It leaves system jobs alone**: The app reads only `~/Library/LaunchAgents/`. Jobs under Others are view only, and the switch and buttons work only on My jobs.
- **What else it reads**: The end of the log file that a job's settings file points to, and the job's state from `launchctl`.
- **Where data lives**: Descriptions and projects are in `~/Library/Application Support/Launchduck/jobs.json`, and original settings files saved before schedule edits are in the `backups` folder next to it.


### How do I remove it?

1. Quit Launchduck, then drag it from `Applications` to the Trash.
2. To also remove the app's own data (descriptions, projects, backups), delete the folder below. Run this in Terminal; it deletes that folder and everything in it.

```sh
rm -rf ~/Library/Application\ Support/Launchduck
```

Removing the app does not touch your jobs. They keep running as before.


### Let me know!

Found something weird, broken, or a feature you wish Launchduck had? Drop it on [GitHub Issues](https://github.com/angar2/launchduck/issues). No formality needed.

Bug reports get fixed faster with these details:

- macOS version
- Launchduck version
- What you did and what went wrong


## Build from source

You need Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
xcodegen generate
xcodebuild -scheme Launchduck -destination 'platform=macOS,arch=arm64' -derivedDataPath DerivedData build
open DerivedData/Build/Products/Debug/Launchduck.app
```

The scripts in `Scripts/` that sign, notarize, and publish releases are for the author's own Mac and accounts. If you fork Launchduck, change `SUFeedURL` and `SUPublicEDKey` (set in `project.yml` as `SPARKLE_FEED_URL` and `SPARKLE_PUBLIC_KEY`) to your own. Otherwise your builds update from this project's releases.

Run the tests with `xcodebuild test -scheme Launchduck -destination 'platform=macOS,arch=arm64' -derivedDataPath DerivedData`. They use only temporary folders and prepared `launchctl` output, and never touch real jobs.


## License

MIT License. See the [LICENSE](LICENSE) file for details. Third-party notices (Sparkle, the update framework bundled in the app) are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md), and the same file is inside the app at `Contents/Resources`.
