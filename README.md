# homebrew-tg-ws-proxy

A Homebrew Cask for [TG WS Proxy](https://github.com/Flowseal/tg-ws-proxy), a
menu bar app that runs a local MTProto/WebSocket bridge proxy for Telegram
Desktop.

> **This is an independent packaging project.** It is not affiliated with,
> endorsed by, or officially maintained by Flowseal. The application and its
> release artifacts are produced by the upstream project.

## Why a Cask?

Upstream publishes no standalone macOS CLI binary. The only macOS artifact is a
universal `.app` bundle distributed in a DMG, and the application is a menu bar
agent (`LSUIElement`). A Homebrew **Cask** is therefore the correct format: it
installs the app bundle, quits it on uninstall, and can remove its local data.

## Install

```bash
brew tap ktkv419/tg-ws-proxy
brew trust --cask ktkv419/tg-ws-proxy/tg-ws-proxy
brew install tg-ws-proxy
```

On Homebrew 7 and newer, `brew trust` is required before a third-party tap's
casks can be loaded by short name. The command above trusts only this cask. If
your Homebrew version does not have that command, skip it. `brew install
--cask tg-ws-proxy` is equivalent and makes the package type explicit.

A one-command alternative that auto-taps and trusts only the cask is:

```bash
brew install --cask ktkv419/tg-ws-proxy/tg-ws-proxy
```

After installation, launch **TG WS Proxy** from Applications or Spotlight. It
opens a first-run window and then lives in the menu bar; it has no Dock icon.
The proxy listens on `127.0.0.1:1443` by default. Use the tray menu to open the
proxy link in Telegram or copy it manually.

### Gatekeeper

The upstream macOS build is ad-hoc signed and **not notarized by Apple**. If
macOS blocks the first launch, open **System Settings → Privacy & Security** and
choose **Open Anyway**, or run:

```bash
xattr -dr com.apple.quarantine "/Applications/TG WS Proxy.app"
```

This is an upstream signing limitation, not a packaging error.

## Upgrade

```bash
brew update
brew upgrade --cask tg-ws-proxy
```

Check for available versions with:

```bash
brew outdated --cask tg-ws-proxy
```

## Uninstall

```bash
brew uninstall --cask tg-ws-proxy
brew untap ktkv419/tg-ws-proxy
```

To also remove configuration, logs and other application data:

```bash
brew uninstall --cask --zap tg-ws-proxy
```

The app stores its data in `~/Library/Application Support/TgWsProxy`.

## Supported architectures and macOS versions

The upstream DMG is **universal2** and contains both `arm64` (Apple Silicon) and
`x86_64` (Intel) slices. One artifact and one checksum serve both architectures;
CI verifies both slices after installation.

Upstream minimums are Intel macOS 10.15+ and Apple Silicon macOS 11.0+. Current
Homebrew itself only supports newer macOS releases, so the practical minimum is
Homebrew's supported macOS version.

## Automatic updates

A GitHub Actions workflow checks for updates **once per hour** (`23 * * * *`)
and can also be started manually. It:

1. Queries the latest stable release of `Flowseal/tg-ws-proxy`, ignoring drafts
   and prereleases unless explicitly requested.
2. Compares the release with the version in `Casks/tg-ws-proxy.rb` and exits
   successfully without changes when they match.
3. Requires the exact asset `TgWsProxy_macos_universal.dmg`, validates its
   metadata and URL, downloads it, and calculates SHA256 independently.
4. Cross-checks the checksum against GitHub's asset digest when available.
5. Updates the cask, validates Ruby syntax and `brew style`, then pushes the
   fixed bot branch `automation/update-tg-ws-proxy`.
6. Opens or updates a single pull request containing the previous and new
   versions, release URL, checksum and supported architectures.

The workflow never pushes to `main`, never executes upstream scripts, and never
merges pull requests. Re-running it for the same release is a no-op: it creates
no duplicate branch commits or PRs.

Because the PR is opened by the GitHub Actions bot, GitHub may hold its
`pull_request` CI run for maintainer approval. Approve the run from the PR's
Checks or Actions tab. No personal access token or secret is required, and the
workflow itself never merges.

### Manual trigger

From the repository's **Actions → Check upstream release → Run workflow**, or:

```bash
gh workflow run check-upstream.yml --repo ktkv419/homebrew-tg-ws-proxy

# Optional inputs:
gh workflow run check-upstream.yml --repo ktkv419/homebrew-tg-ws-proxy \
  -f version=v1.12.0 \
  -f allow_prerelease=false \
  -f dry_run=false
```

A `dry_run` run resolves, downloads and verifies the release but does not create
a commit or PR.

## Troubleshooting

**`Cask 'tg-ws-proxy' is unavailable`** — tap the repository first, and remember
that this is a cask:

```bash
brew tap ktkv419/tg-ws-proxy
brew trust --cask ktkv419/tg-ws-proxy/tg-ws-proxy
brew install tg-ws-proxy
```

**macOS says the app cannot be opened** — follow the Gatekeeper section above.

**The app seems to do nothing after launch** — it is a menu bar app with no Dock
icon. Look for the TG icon in the menu bar.

**Port 1443 is already in use** — quit another instance or change the port in
the app settings; inspect the listener with `lsof -nP -iTCP:1443 -sTCP:LISTEN`.

**Logs and configuration** — `~/Library/Application Support/TgWsProxy/proxy.log`
and `config.json`. A crash log, when present, is `crash.log` in the same folder.

**Reset the application** — quit it, then
`brew uninstall --cask --zap tg-ws-proxy` and reinstall.

**No update PR was created** — inspect the workflow run. The repository setting
**Allow GitHub Actions to create and approve pull requests** must be enabled.
Failures also occur if upstream renames the asset, publishes only a prerelease,
or the GitHub API rate limit is exhausted; the workflow fails with a diagnostic
rather than packaging an unexpected file.

**The update PR has no checks yet** — GitHub may require a maintainer to
approve workflow runs for PRs opened by the Actions bot. Open the PR's Checks
tab and approve the run.

## Maintainer notes

- `scripts/update.sh [--dry-run] [--version vX.Y.Z] [--allow-prerelease]`
  resolves and updates the cask. With no arguments it uses the latest stable
  release.
- `scripts/validate.sh` checks cask structure, URL and checksum. Add
  `--skip-download` for structure-only checks.
- `.github/workflows/test.yml` runs Linux lint/checksum validation and a macOS
  audit/install/architecture check. It does not launch the GUI app.
- GitHub Actions are pinned to commit SHAs; Dependabot keeps the pin current.
- Upstream releases are immutable, so a tag's asset checksum should not change.

## Links

- Upstream project: <https://github.com/Flowseal/tg-ws-proxy>
- Upstream releases: <https://github.com/Flowseal/tg-ws-proxy/releases>
- This tap: <https://github.com/ktkv419/homebrew-tg-ws-proxy>

## License

The packaging files in this repository are MIT licensed. TG WS Proxy itself is
also MIT licensed and remains copyright of its upstream authors.
