<div align="center">

<img src="assets/logo.jpg" alt="oh-my-repos logo" width="256">

# oh-my-repos

A native macOS menu bar app to instantly find, copy, and clone any GitHub
repository you've starred or own. Inspired by
[RepoBar](https://github.com/steipete/RepoBar), focused on search + quick
actions instead of repo monitoring.

</div>

## Features (planned)

- **Starred + owned repos** — everything you starred or own, fetched via
  GitHub GraphQL and cached locally for instant, offline-friendly search
- **Menu bar + global hotkey** — click the ⭐ icon or press the hotkey
  (default ⌘⇧Space) from anywhere
- **Advanced fuzzy search** — across name, owner, description, language,
  and topics
- **Quick actions** — copy HTTPS/SSH URL, git clone into a default folder,
  download ZIP, open on github.com
- **Pin / bookmark** — keep favorite repos pinned at the top
- **Keychain-stored API token** — no credentials in plain files

## Requirements

- macOS 15 or newer (built and tested on macOS 26 / Apple silicon)
- Xcode Command Line Tools (`xcode-select --install`)
- Git (for the clone quick action)

## Build & run

1. Build the release binary and wrap it into an app bundle:

   ```sh
   Scripts/install.sh
   ```

   The bundle lands in `build/App/oh-my-repos.app`, ad-hoc code-signed so
   it launches locally without Gatekeeper prompts.

2. Launch it:

   ```sh
   open build/App/oh-my-repos.app
   ```

3. Look for the **⭐ circle icon** in your menu bar (top right).

To build a debug version instead: `Scripts/install.sh debug`

## Usage

- **Open the popover** — click the ⭐ icon, or press the global hotkey
  (**⌘⇧Space** by default) from anywhere in macOS
- **Connect** — first use: paste a read-only GitHub Personal Access Token
  and hit **Connect**. The token goes straight into your macOS Keychain and
  your repos sync immediately (with live progress; large lists stream in
  page by page)
- **Search** — fuzzy across name, owner, description, language, and topics;
  multi-word queries are AND-matched
- **Quick filters** — click-activated chips: **All**, **★ Star**, and a
  **Framework ▾** dropdown listing every primary language in your repos
  (checkmark marks the active one; "All Languages" clears it)
- **Sort by Stars** — toggle chip for the idle list ordering (stars
  descending vs. natural sync order; searches always rank by relevance)
- **Paginated list** — 5 repos per page with ‹ › controls; `↑↓` move the
  selection and flip pages at the edges; search/filter changes jump back
  to page 1
- **Keyboard-first** — `↑↓` select · `⏎` open on github.com · `⌥⏎` clone ·
  `⌘C` copy HTTPS URL · `⇧⌘C` copy SSH URL · `⌘P` pin/unpin the selection ·
  `Esc` clear search (or close when already empty)
- **Quick actions** (right-click any repo, or use the shortcuts above):
  - **Copy HTTPS/SSH URL**
  - **Clone to `~/OpenProjects`** — runs `git clone`, reveals the folder in
    Finder, sends a completion notification, and badges the row as cloned;
    cloning an already-cloned repo just reveals it
  - **Download ZIP** — the repo's default-branch archive via your browser
- **Pin** — hover a row (or right-click) for the pin button; pinned repos
  get their own section at the top and persist across restarts
- **⌘R** — re-sync on demand; the popover also auto-syncs in the
  background when the cache is older than 15 minutes
- **Disconnect** — removes the token from the Keychain and clears the cache
- **Quit** — bottom row of the popover

**Settings** (popover footer → Settings…) cover the hotkey recorder, the
clone folder, shallow clones, auto-refresh interval, and **Launch at
login** (via macOS SMAppService — visible in System Settings → Login
Items).

Remaining polish (refinements) lands with Milestone 6; the app icon is
already in — regenerate it any time with `Scripts/make-icon.sh` from
`assets/icon.jpg`.

### Known quirk

The app is ad-hoc code-signed, so after rebuilding it, macOS may ask once
for Keychain access to the stored token — click **Always Allow**.

## How fetching works (adapted from RepoBar)

- **Cache-first** — the popover renders from the local cache instantly;
  GitHub is only asked when data is stale (interval configurable, 15 min
  default) or when a background freshness tick finds it stale
- **REST + ETag conditional requests** — each page is cached with its
  `ETag`; later syncs revalidate with `If-None-Match`, and GitHub answers
  `304 Not Modified` for unchanged pages — **free, no rate-limit cost, no
  data transfer**. Only genuinely changed pages count against the budget
- **Two listing endpoints in parallel** — starred and owned paginate
  separately (100/page) and stream results as they arrive; transient
  gateway failures (502/503/504) retry with backoff
- **Quota tracking** — every response's `X-RateLimit-*` headers update a
  persisted snapshot; the connected view shows remaining requests and the
  reset time
- **Rate-limit cooldowns** — on 403/429 or a rate-limit message the client
  computes a deadline from `Retry-After` / `X-RateLimit-Reset` and refuses
  to auto-refresh until it passes; the pause survives restarts
- **Stale-safe** — a failed sync never wipes good cached data; the view keeps
  showing the last good list with its age

## Widget (Notification Center)

The app ships with a **WidgetKit extension** — pin it to the Notification
Center sidebar or the desktop:

1. Click the date/time in the menu bar → **Edit Widgets** (or System
   Settings → Desktop & Dock)
2. Search for **oh-my-repos**
3. Choose a size:
   - **Small** — total repos synced, starred/owned split, last-sync age
   - **Medium** — your pinned repos (top by stars until you pin some),
     with star counts and sync age

The widget reads the app's shared cache directly, so it works even while
the popover is closed, and the app reloads its timeline automatically after
every sync and every pin change. Clicking the widget opens your GitHub
profile in the browser.

> The whole stack is ad-hoc code-signed for local use. On this macOS,
> **pluginkit refuses to register widget extensions without a real
> code-signing identity** — ad-hoc signing runs the app fine, but the
> widget won't appear in the gallery until the bundles are signed with an
> Apple Development certificate. Fix: install Xcode, add your Apple ID in
> Settings → Accounts, and let it create a Development certificate;
> `Scripts/install.sh` then picks the identity up automatically
> (it also keeps `/Applications/oh-my-repos.app` in sync, since widgets
> only register from there).

## GitHub token setup

The app authenticates with a Personal Access Token, stored in your
macOS Keychain — never in chat, files, or logs.

1. Go to <https://github.com/settings/tokens>
2. Create a token:
   - **Fine-grained (recommended):** read-only access to *Repositories*
     (metadata, contents) and *Starring* — or
   - **Classic:** scopes `repo` + `read:user`
3. Paste it into the popover's Connect field — it is saved to the
   Keychain, never written anywhere else

## Development

Run the binary directly without bundling (faster iteration):

```sh
swift run
```

Run the test suite (search engine, filters, ranking):

```sh
Scripts/run-tests.sh
```

Project layout:

```
Sources/OhMyRepos/            # app shell (executable)
├── App.swift                 # entry point, activation policy, hidden Edit menu
├── MenuBarController.swift   # status item + popover
└── Views/
    ├── PopoverView.swift     # connect ↔ connected UI
    ├── RepoListView.swift    # search, filters, pins, pagination, keyboard nav
    └── SettingsView.swift    # hotkey recorder, clone folder, login item
Sources/OhMyReposKit/         # logic library (testable)
├── AppModel.swift            # central state: token, sync, cache, pins, settings
├── Models/Repo.swift         # repository model
├── Search/SearchEngine.swift # fuzzy scoring, filters, sections
├── Support/HotKeyFormatter.swift
└── GitHub/                   # Keychain, REST+ETag client, disk cache, quota
Sources/OhMyReposWidget/      # WidgetKit extension (small + medium)
Tests/OhMyReposKitTests/      # swift-testing suite
Scripts/install.sh            # build + bundle app & widget + codesign
Scripts/run-tests.sh          # test runner (CLT-compatible)
Scripts/make-icon.sh          # pack assets/icon.jpg into assets/AppIcon.icns
build/App/oh-my-repos.app     # output bundle with PlugIns/widget.appex
```

Rebuild and relaunch after code changes:

```sh
Scripts/install.sh && open build/App/oh-my-repos.app
```

(If the old instance is still running, quit it first via the popover's
Quit button, or `pkill -x oh-my-repos`.)

## Roadmap

- [x] M1: SwiftPM skeleton, menu bar icon, popover, .app bundling
- [x] M2: GitHub PAT auth (Keychain), GraphQL fetch of starred + owned repos, disk cache
- [x] M3: fuzzy search, full repo list, filters, pin/bookmark, keyboard navigation
- [x] M4: quick actions — copy URL, git clone, download ZIP, open on github.com
- [x] M5: global hotkey, settings window, launch at login
- [x] M5.5 (user request): paginated list (5/page), REST + ETag 304 caching to cut API usage
- [x] M5.6 (user request): quick-filter redesign — All/Star chips, Framework language dropdown, Sort by Stars toggle
- [ ] M6: polish — keyboard shortcuts, empty/error states
- [x] M7 (user request): Notification Center widget — small & medium sizes,
      pinned/top repos, auto-reload on sync and pin changes
- [x] M8 (user request): app icon — custom art (`assets/icon.jpg`) packed by
      `Scripts/make-icon.sh` into `assets/AppIcon.icns`, bundled via
      `CFBundleIconFile`
