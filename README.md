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

## Usage (current state — Milestone 1 skeleton)

- **Open the popover** — click the ⭐ icon in the menu bar
- **Close it** — click anywhere outside the popover
- **Connect to GitHub** — opens the fine-grained token creation page; the app itself asks for the token in Milestone 2
- **GitHub / Project repo** — open in your browser
- **Quit the app** — bottom row of the popover

Search, pins, and quick actions arrive with Milestones 2–4.

## GitHub token setup (needed from Milestone 2)

The app authenticates with a Personal Access Token, stored in your
macOS Keychain — never in chat, files, or logs.

1. Go to <https://github.com/settings/tokens>
2. Create a token:
   - **Fine-grained (recommended):** read-only access to *Repositories*
     (metadata, contents) and *Starring* — or
   - **Classic:** scopes `repo` + `read:user`
3. Copy the token — you'll paste it directly into the app's Settings
   field, which writes it straight into the Keychain

## Development

Run the binary directly without bundling (faster iteration):

```sh
swift run
```

Project layout:

```
Sources/OhMyRepos/
├── App.swift               # entry point, activation policy
├── MenuBarController.swift # status item + popover
└── Views/PopoverView.swift # SwiftUI popover content
Scripts/install.sh         # build + bundle + codesign
build/App/oh-my-repos.app   # output bundle (gitignored)
```

Rebuild and relaunch after code changes:

```sh
Scripts/install.sh && open build/App/oh-my-repos.app
```

(If the old instance is still running, quit it first via the popover's
Quit button, or `pkill -x oh-my-repos`.)

## Roadmap

- [x] M1: SwiftPM skeleton, menu bar icon, popover, .app bundling
- [ ] M2: GitHub PAT auth (Keychain), GraphQL fetch of starred + owned repos, disk cache
- [ ] M3: fuzzy search, repo list, pin/bookmark
- [ ] M4: quick actions — copy URL, git clone, download ZIP, open on github.com
- [ ] M5: global hotkey, settings window, launch at login
- [ ] M6: polish — keyboard shortcuts, empty/error states, app icon
