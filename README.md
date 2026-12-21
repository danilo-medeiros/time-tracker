# Time Tracker

A local-first macOS app for tracking time spent on tasks and projects. Start a timer with a description, optionally assign it to a project, or reuse a recent entry.

## Install — no build tools needed

Requires **macOS 13 Ventura or later**. The universal download runs on **Apple Silicon and Intel** Macs.

1. When a packaged release is available, open the [latest release](https://github.com/danilo-medeiros/time-tracker/releases/latest).
2. Download **Time-Tracker-VERSION-macOS-universal.zip** under **Assets**. Choose the app ZIP, not “Source code.”
3. Unzip it and drag **Time Tracker.app** into **Applications**.
4. Open **Time Tracker**. The tracker opens in its own window and appears in the Dock.

### First launch on macOS

These releases are **ad-hoc signed, not Apple Developer ID signed or notarized**. If macOS blocks the first launch, dismiss the message, open **System Settings → Privacy & Security**, and select **Open Anyway** for Time Tracker. Confirm the prompt, then open the app again if needed. Only approve a download you trust. See [Apple’s guidance](https://support.apple.com/en-us/102445). An organization-managed Mac may require administrator help.

### Updates and launch at login

Quit Time Tracker with Command-Q, then download the newer release and replace the app in Applications. A running timer continues counting across quits and restarts. Data is saved separately from the app bundle.

For launch at login, add **Time Tracker** in **System Settings → General → Login Items**.

### Verify a download (optional)

Download `SHA256SUMS.txt` beside the app ZIP and run this in the folder containing both files:

```sh
shasum -a 256 -c SHA256SUMS.txt
```

The ZIP should report `OK`.

## Use

- In **Tracker**, type what you’re working on, then press Return or click Play.
- As you type, earlier activities from the selected project are suggested below the field. Use ↑/↓ and Return, or click one, to start it again; press Esc to hide the list.
- Use the project menu in the timer card to select a project. Create projects from that menu or from **Projects** in the sidebar.
- While tracking, the timer card displays the elapsed time and a square stop icon above your entry history. Click the activity name to rename it without stopping the timer; press Return to save or Esc to cancel.
- Browse completed entries below the timer. Repeated activity names within the same day and project are grouped with a combined duration. Expand a group to see its individual sessions.
- While idle, click an individual entry to restart it. Use its **…** menu to edit or delete it.
- Open **Reports** to see completed hours by day for a calendar week or month. Use the arrows to browse earlier periods.

## Monthly invoices

In **Invoices**, add your business details and create each client with their hourly rate and currency. Leave **Generate hourly invoices** off for clients you bill separately. In **Projects**, edit each project to assign its client.

Select a client and month in **Invoices** to review all completed billable time, grouped by task under each project. **Issue Invoice** saves the invoice number and details, and **Export PDF** saves a copy of the issued invoice.

## Calendar sync

To mirror your completed sessions in Apple Calendar, open **Time Tracker → Settings**, allow Calendar access, choose a writable destination, and click **Enable Sync**. For a separate calendar, create one in Calendar using **File → New Calendar** before choosing the destination.

The first sync includes existing completed entries. Time Tracker updates or removes its events when you edit or delete the corresponding entries. **Sync Now** retries a sync, and **Turn Off Sync** stops future updates while keeping the events already in Calendar.

## Local data

New installations save projects and all time entries, including any running timer, in `~/Library/Application Support/Time Tracker/tracking.json`. If you used the local version before the rename, Time Tracker can continue using your existing file in `~/Library/Application Support/Clockify Bar/`. To back up the tracker, quit the app and copy its `tracking.json` file. Entries recorded in the online Clockify service stay in your Clockify account.

## MCP server

Time Tracker provides a local MCP server for clients that launch a server over standard input and output. It can read and write timers, sessions, projects and billing data, and generate reports using the same store as the app. See [MCP setup and tool reference](MCP/README.md).

## Development

Building from source requires Xcode or compatible Swift tools (Swift 5.9+). Clone the repository, then build:

```sh
git clone https://github.com/danilo-medeiros/time-tracker.git
cd time-tracker
bash scripts/build-app.sh
open "dist/Time Tracker.app"
```

To run during development or run the test suite:

```sh
swift run TimeTracker
swift test
```

`Sources/TimeTrackerCore` contains the local file store and data models. `Sources/TimeTracker` contains the SwiftUI window and tracking state. Tests use temporary local stores.

Pushes to `main` and pull requests run tests on Apple Silicon and Intel Macs. Publishing a version tag builds and uploads the universal app to GitHub Releases. See [the release guide](docs/RELEASING.md) for the workflow and local packaging instructions.
