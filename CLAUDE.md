# Aerial Home

A home screen for rooted LG webOS TVs: a plain web app in `app/` with no framework, bundler
or dependencies, plus a root shell script that brings it to the front. It should feel like
part of the TV, so judge a change by how fast and smooth it is with a remote on a real TV.
[README.md](README.md) covers features, how the home-screen takeover works, and the tools.

## Public repository

Everything here is public, including commit metadata. Commit with a GitHub noreply address,
and keep TV addresses, keys and personal details out of files, commit messages, pull requests
and releases. Examples use `<tv>`.

## Code that runs on the TV

- `app/*.js` runs unbuilt on Chromium 79: no `?.`, `??`, flex `gap` or `inset`. Match the
  existing `var` and function style.
- `app/home/*` runs under busybox `sh` as root. `pkill -f <pattern>` also matches the shell
  that runs it, so use pid files as the watcher does.
- `app/data.js` is generated. Change `tools/catalog/` or `tools/build-data.py` and run the
  script.
- User-facing text goes in `app/i18n.js`, in both `en` and `de`.

## webOS behaviour that isn't obvious

- The Homebrew Channel's `spawn` passes on only its first reply unless the payload has
  `subscribe: true`, and it never ends the process it started.
- Home Chooser opens as an overlay, so the page gets no `visibilitychange` when it closes.
- Don't add `requiredPermissions` for Home Chooser to `appinfo.json`: the app would then fail
  to install on TVs that don't have it.
- The TV stores `localStorage` per app id and can lose it. Settings are also kept in
  `/var/lib/webosbrew/aerialhome/settings.json`; nothing may save settings before `boot()`,
  or defaults could replace the real ones.
- The Homebrew Channel's `exec` fails when the command exits non-zero, so end a command that
  may find nothing (`ls`, `cat`) with `; true`.
- The app id was `io.aerialhome` up to 1.6.0, and `io.aerialhome.tube` is a different app:
  match ids whole.
- `luna-send` output varies in spacing (`"state": "Active"`), so allow for spaces when matching.

## Checking a change

There is no test suite. `TV=root@<tv> tools/deploy.sh` builds, installs and starts the app;
`tools/cdp.mjs` then runs code in it, sends keys and takes screenshots. Keys sent this way
bypass LG Input Hook, so they can't test its Home button mapping. For a speed change, measure
before and after on the TV: a desktop browser hides the stutter.

## Releasing

1. Set the same version in `app/appinfo.json` and `VERSION` in `app/app.js`.
2. Run `tools/deploy.sh`, test on the TV, and release that same package from `build/`. Each
   build has new timestamps, so building again gives a file nobody tested.
3. Create the GitHub release `v<version>` with three files: the `.ipk`,
   `io.github.samyn92.aerialhome.manifest.json` and `SHA256SUMS` covering both. The Homebrew store
   submission reads the manifest from the latest release, so keep these names.
