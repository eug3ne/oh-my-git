# oh-my-repos

A native macOS menu bar app to instantly find, copy, and clone any GitHub
repository you've starred or own. Inspired by
[RepoBar](https://github.com/steipete/RepoBar), focused on search + quick
actions.

## Status

Milestone 1 — skeleton (menu bar item + popover).

## Build & run

```sh
Scripts/make-app.sh        # builds release and bundles oh-my-repos.app
open build/App/oh-my-repos.app
```

During development:

```sh
swift run                  # runs the binary directly (no bundle)
```

## Roadmap

- [x] M1: SwiftPM skeleton, menu bar icon, popover, .app bundling
- [ ] M2: GitHub PAT auth (Keychain), GraphQL fetch of starred + owned repos, disk cache
- [ ] M3: fuzzy search, repo list, pin/bookmark
- [ ] M4: quick actions — copy URL, git clone, download ZIP, open on github.com
- [ ] M5: global hotkey, settings window, launch at login
- [ ] M6: polish — keyboard shortcuts, empty/error states, app icon
