# oh-my-repos

A native macOS menu bar app to instantly find, copy, and clone any GitHub
repository you've starred or own. Inspired by
[RepoBar](https://github.com/steipete/RepoBar), focused on search + quick
actions instead of repo monitoring.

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

## Usage (current state — Milestone 2)

- **Open the popover** — click the ⭐ icon in the menu bar
- **Connect** — first use: paste a read-only GitHub Personal Access Token
  and hit **Connect** (or just press ⏎). The token goes straight into your
  macOS Keychain and your repos sync immediately
- **Connected view** — your account, starred/owned counts, and a preview of
  your top repos (click a row to open it on github.com)
- **⌘R** — re-sync on demand; the popover also auto-syncs in the
  background when the cache is older than 15 minutes
- **Disconnect** — removes the token from the Keychain and clears the cache
- **Quit** — bottom row of the popover

Search, pins, and quick actions arrive with Milestones 3–4.

## How fetching works (adapted from RepoBar)

- **Cache-first** — the popover renders from the local cache instantly;
  GitHub is only asked when data is stale (>15 min)
- **Two light GraphQL queries** — starred and owned paginate separately;
  transient gateway failures (502/503/504) retry with backoff
- **Quota tracking** — every response's `X-RateLimit-*` headers update a
  persisted snapshot; the connected view shows remaining GraphQL points and
  the reset time
- **Rate-limit cooldowns** — on 403/429 or a `RATE_LIMITED` error the client
  computes a deadline from `Retry-After` / `X-RateLimit-Reset` and refuses to
  auto-refresh until it passes; the pause survives restarts
- **Stale-safe** — a failed sync never wipes good cached data; the view keeps
  showing the last good list with its age

### Known quirk

The app is ad-hoc code-signed, so after rebuilding it, macOS may ask once
for Keychain access to the stored token — click **Always Allow**.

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

Project layout:

```
Sources/OhMyRepos/
├── App.swift               # entry point, activation policy
├── AppModel.swift          # central state: token, sync, cache
├── MenuBarController.swift # status item + popover
├── Models/Repo.swift       # repository model
├── GitHub/
│   ├── KeychainStore.swift  # PAT storage (macOS Keychain)
│   ├── GitHubClient.swift   # GraphQL fetch + pagination + dedupe
│   └── RepoStore.swift      # disk cache (Application Support)
└── Views/PopoverView.swift  # connect + connected UI
Scripts/install.sh           # build + bundle + codesign
build/App/oh-my-repos.app    # output bundle (gitignored)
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
- [ ] M3: fuzzy search, repo list, pin/bookmark
- [ ] M4: quick actions — copy URL, git clone, download ZIP, open on github.com
- [ ] M5: global hotkey, settings window, launch at login
- [ ] M6: polish — keyboard shortcuts, empty/error states, app icon
