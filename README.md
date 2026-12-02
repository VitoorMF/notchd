# notchd

**English** · [Português](README.pt-BR.md)

*A daemon that lives in the notch, like `launchd` and `sshd`.*

Turns the MacBook notch into an island with widgets. Hover over the notch and it opens with whatever you choose: today's habits, your schedule, a pomodoro timer, Spotify, your Claude usage limit and more. While Claude Code is working, a little pixel-art buddy hangs from the notch and pokes you when it's done.

A native macOS app, built with SwiftUI. It's a personal project, free and open source.

![notchd in use: the island opens, habits get checked, pomodoro, a track change and the Claude buddy](docs/demo.gif)

The interface is available in **English** and **Brazilian Portuguese**, and follows your Mac's language. To pick one yourself, open the editor's **General** settings and use **Language**.

## What's in it

- **An island that opens on hover.** It springs open and closes by itself. When closed, it can show a summary next to the notch, like today's habits and the days left until an event.
- **Widgets**, up to 4 at a time:
  - **Heading to…:** today's date, the days until an event (an exam, a trip, a concert…) and the progress of a period, like a vacation.
  - **Habits:** today's list, to check off.
  - **Week:** the habits done in the last 7 days.
  - **Schedule:** the current block and the next one, mixing your routine with today's events from the macOS Calendar. Between blocks, it shows "Free".
  - **Clock:** the time and how much of the day has passed.
  - **Pomodoro:** a focus and break timer, with the time showing on the closed island.
  - **Claude:** your plan's usage limit, for the 5-hour window and the week.
  - **Now Playing:** the Spotify track, with cover art, controls and volume.
  - **Water:** today's glasses, your goal and a reminder to drink.
  - **Note** and **Countdown:** you can have more than one of each.
- **A drag-and-drop editor.**
  - The real island sits at the top; below it, a tray with the widgets. Drag one onto the island to add it, or onto another widget to swap them.
  - On the island, drag sideways to reorder, or down to remove.
  - With a free slot on the island, the **+** next to the edit button adds a widget right there, without opening the editor.
  - Click a widget to open its settings, with a live preview next to them and a dedicated editor for each: wheels for the Pomodoro, a day ruler for Heading to… and a timeline for the Schedule.
  - Dates and times change by scrolling over them (trackpad or mouse wheel) or by dragging up and down.
- **The schedule as a timeline.**
  - One routine for weekdays and another for the weekend.
  - Drag a block to change its time and pull its bottom edge to change its duration, in 15-minute steps (5-minute steps with ⌥). Double-click an empty spot to create a block there.
  - Blocks don't have to touch: you can leave free time between them.
- **Calendar events (Google, iCloud, Outlook…).**
  - notchd reads the macOS Calendar app, so any account added there works. For Google Calendar, add the account in **System Settings › Internet Accounts**.
  - In the Schedule settings, under **Mac calendars**, click **Connect** and choose which calendars to include.
  - Today's events show up in the widget and in a column next to the timeline, in each calendar's color. Clicking an event opens Calendar.
  - It's read-only: notchd never creates or changes events. All-day and canceled events are left out.
- **The Claude buddy.** It hangs from the notch while Claude Code is working:
  - a light bulb when it's thinking;
  - a hard hat and a pickaxe when it's running tools;
  - a speech bubble when it's writing.

  When Claude finishes, the buddy pokes you, and it raises its hand when Claude asks a question or needs permission. You can also have the buddy show up only for those alerts.
- **Alerts.** The island tells you when a schedule block or event starts, when you complete your day, and when Claude finishes its turn, is waiting for you or is getting close to the limit.

![Customizing: removing widgets from the island and adding others through the editor](docs/personalizar.gif)

![The open island with today's widgets, habits and schedule](docs/ilha-aberta.png)

![Widgets: week, pomodoro, Claude limit and countdown](docs/widgets.png)

![Spotify: cover art and equalizer on the closed island, and the widget](docs/spotify.png)

![The Claude buddy working and writing](docs/bichinho.png)

## Install

Requires **macOS 14 (Sonoma) or later**. It looks best on a MacBook with a notch, but works on any Mac: without a notch, the island becomes a pill at the top of the screen.

### Download the app

1. Download the notchd zip from the [latest release](https://github.com/VitoorMF/notchd/releases/latest) and unzip it.
2. Drag `notchd.app` to your **Applications** folder and open it.
3. macOS will block it the first time, because the app is not signed or notarized by Apple (that requires a paid developer account). Go to **System Settings › Privacy & Security**, scroll to the notice about notchd and click **Open Anyway**.

### Or build it yourself

Requires **Xcode 16 or later**.

```bash
git clone https://github.com/VitoorMF/notchd.git
cd notchd
xcodebuild -project notchd.xcodeproj -scheme notchd -configuration Release -derivedDataPath build build
open build/Build/Products/Release/notchd.app
```

You can also open `notchd.xcodeproj` in Xcode and press ⌘R. An app built on your own machine opens right away, with no Gatekeeper warning.

### Using it

The app lives only in the menu bar, under the sun icon, and doesn't show in the Dock. From the menu you can:
- open the editor (**Edit Widgets…**, ⌘,);
- turn on **Open at Login**;
- find the data file (**Show Data File**);
- download a new version, when there is one.

## Privacy and permissions

Everything runs on your Mac. There is no server of its own, no account and no data collection.

- **Your data** (habits, schedule, dates and widgets) is stored in `~/Library/Application Support/notchd/dados.json`.
- **New versions.** Once a day the app asks GitHub (`api.github.com`) for the latest published release of this repository. It sends nothing besides the request and doesn't download or install anything: it only shows an alert on the island and adds a menu item that opens the page. You can turn it off in the menu, under **Notify Me of New Versions**.
- **Calendar.**
  - Only used if you click **Connect** in the Schedule settings. macOS then asks once whether notchd may access your Calendar.
  - The app reads today's events through EventKit, the same framework the Calendar app uses. Syncing with Google, iCloud and others is handled by macOS itself: notchd doesn't sign in to any account.
  - Nothing is changed in your calendars, and no event is saved to `dados.json`.
  - To turn it off, use the button in the Schedule settings or revoke access in **System Settings › Privacy & Security › Calendars**.
- **Spotify.**
  - The app talks to the Spotify app through AppleScript, so macOS asks for **Automation** permission once.
  - It only does that while the widget is on the island, and it never launches Spotify by itself.
  - Cover art is downloaded from Spotify's image server.
  - The web player isn't supported.
- **Claude.**
  - **End of turn and the buddy:** the app reads Claude Code's local logs, in `~/.claude/projects`, to know when a session is thinking, working or done. None of that leaves your Mac.
  - **Limit widget:** the app uses Claude Code's own login, stored in the Keychain as `Claude Code-credentials`. With it, it checks your plan's usage at `api.anthropic.com`. This only happens with **Usage limit** turned on in the Claude settings. It turns on by itself when you put the Claude widget on the island; when off, the app doesn't touch the Keychain and limit alerts don't show.
  - **Login renewal:** when the login expires, the app renews it at `platform.claude.com` and writes the new login back to the same Keychain item, as Claude Code would.
  - **Where the token goes:** it's only sent to those two Anthropic addresses, and it's never logged or stored anywhere else.
  - **Unofficial endpoint:** the usage endpoint isn't publicly documented and may change, in which case the widget stops working.
  - **Access prompt:** the first time the limit is turned on, macOS asks whether the app may access that Keychain item.
  - **Permission requests (optional):** to alert you when Claude Code asks for permission, notchd can install a hook in `~/.claude/settings.json`, turned on in the Claude settings (**Permission requests**). It keeps a copy of the original file, and turning it off removes the hook. The hook only writes the alerts to a local file in `~/Library/Application Support/notchd/`.

## Uninstall

1. In the Claude settings, turn off **Permission requests** (this removes the hook from `~/.claude/settings.json`).
2. In the app's menu, turn off **Open at Login** and click **Quit**.
3. Delete `notchd.app` and the folder `~/Library/Application Support/notchd`.

## Development

The default signing is ad-hoc, which builds on any Mac. The catch is that after every rebuild macOS asks for your password again to read the Claude Code login. To avoid that, create a `Signing.local.xcconfig` with your development certificate; the steps are in [Signing.xcconfig](Signing.xcconfig) (in Portuguese, like the code comments).

The code is in `notchd/`:

| File | What's in it |
|---|---|
| `NotchdApp.swift` | App, menu, panel and the wiring between the parts |
| `IslandModel.swift` | Island states (closed, alert, open) and notch geometry |
| `IslandView.swift` | Drawing the island, animations, dragging widgets |
| `Widgets.swift`, `Pomodoro.swift`, `Spotify.swift` | Widgets |
| `CalendarSource.swift` | Today's events from the macOS Calendar (EventKit) |
| `ClaudeMonitor.swift`, `ClaudeHook.swift` | Claude Code usage limit and activity, and the permission hook |
| `Mascots.swift` | The pixel-art buddy and the confetti |
| `Updates.swift` | New-version alert, checking GitHub Releases |
| `Demo.swift` | Demo mode (`--demo`), for recording videos |
| `L10n.swift`, `Localizable.xcstrings` | Interface language and the English and Portuguese texts |
| `EditorView.swift`, `Scrub.swift` | The editor window and the scrub-to-change fields |
| `RoutineStore.swift`, `Models.swift` | Data, the day's routine and alerts |

### Translations

The texts in the code are in Portuguese and go through `tr("…")`; the Portuguese text is the key, and [Localizable.xcstrings](notchd/Localizable.xcstrings) holds the English and Portuguese versions of each. When you add a text, wrap it in `tr()` and build in Xcode: the new key shows up in the catalog, ready for both translations. The app picks Portuguese for Macs set to Portuguese and English for everyone else; to force one, run it with `-appLanguage en` or `-appLanguage pt-BR`.

The app icon is drawn by a script: `swift tools/make-icon.swift out.png` renders the 1024 px image, and the smaller sizes in `notchd/Assets.xcassets` come from it.

Useful options for testing, running the executable at `notchd.app/Contents/MacOS/notchd`:

| Option | What it does |
|---|---|
| `--snapshot file.png` | Draws the island and widget states into an image and quits |
| `--demo` | Recording mode: sample data and a backdrop that covers the screen. Space runs an automatic tour, keys 1 to 5 change the buddy and Esc quits |
| `--demo-alert claude` | Cycles the buddy through all its moods |
| `--demo-alert confetti` | Shows the day-complete alert |
| `--dump-editor file.png geral` | Saves the editor window; also accepts `galeria`, `tipo:agenda` or `vaga:0` |
| `--update-check` | Checks the latest GitHub release and prints whether it's newer than the installed one |
| `--claude-print` | Prints the limit and activity read from Claude |

With `--dump-editor`, the variable `NOTCH_EDITOR_HEIGHT=1000` makes the window taller, so everything fits in the image.

### Publishing a version

The new-version alert looks at GitHub Releases, not commits. To notify people:

1. Bump the project's `MARKETING_VERSION` (for example, from `1.0` to `1.1`) and commit.
2. Create a tag with the same number and a leading `v`, and push it: `git tag v1.1 && git push origin v1.1`.
3. On GitHub, publish a release from that tag, with the changes in the description.

Drafts and pre-releases don't notify anyone.

## Disclaimer

A personal project, not affiliated with Apple, Anthropic or Spotify. "Claude" is a trademark of Anthropic and "Spotify" is a trademark of Spotify AB. The logos appear only to indicate the integrations.

## License

[MIT](LICENSE)
