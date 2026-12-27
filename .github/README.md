# Portmaster fork

[Portmaster](https://github.com/safing/portmaster) with a few extra changes, as an installer for Windows. This is not an official Safing build. For Portmaster itself, see the [original README](../README.md).

The `fork` branch is the newest official release plus these commits:

- **Clean up dead profiles:** *All Apps > Manage > Clean up dead profiles* deletes the profiles of uninstalled apps ([pull request](https://github.com/safing/portmaster/pull/2361)).
- **Light background app:** the tray app loads the dashboard only while it is open, so it uses a few MB in the background instead of about 100. On Windows, the prompt window also appears again ([pull request](https://github.com/safing/portmaster/pull/2362)).
- **Prompt window layout:** long program paths wrap, instead of pushing the Allow and Block buttons out of the window.
- **No self-updates:** Portmaster's own updater is off for the software, because it would replace the fork with the official version. Filter lists and other intelligence data still update by themselves.
- **Installer:** starts the service after an update, instead of leaving the firewall off until the next reboot.

To see them all, [compare the branch with the official release](https://github.com/Comprehensive-Jason/portmaster/compare/v2.2.9...fork).

## Install

**With UniGetUI** (v2027.1.0 or newer), which also installs the updates:

1. Run this once in PowerShell as administrator. It adds the releases of this repository as a source ([script](../packaging/fork/setup-unigetui.ps1)).

   ```powershell
   irm https://raw.githubusercontent.com/Comprehensive-Jason/portmaster/fork/packaging/fork/setup-unigetui.ps1 | iex
   ```

2. Restart UniGetUI and install **Portmaster (fork)**. If Portmaster is already installed, it shows up as an update.
3. When WinGet offers an update for **Portmaster** (`Safing.Portmaster`), choose to ignore it. That one is the official version, and would replace the fork.

**By hand:** run the setup file of the [latest release](https://github.com/Comprehensive-Jason/portmaster/releases/latest). The files are not signed, so Windows may warn about them.

Settings and app profiles are kept, both when you install the fork over the official version and when you go back by running the [official installer](https://safing.io/download/).

## New versions

Versions are the official version plus a build number: `2.2.9.1` is the first build of the fork on top of Portmaster 2.2.9.

[A workflow](workflows/fork-release.yml) publishes a new build:

- after every push to `fork`
- after every new official release (checked once a day): it puts the commits of the fork on top of the new version

Before publishing, it runs the unit tests, then installs the official version on a fresh Windows machine and updates it to the new build with UniGetUI ([test](../packaging/fork/test-installer.ps1)). It then checks that the dashboard and the prompt window work ([test](../packaging/fork/test-ui.ps1)). If something fails, nothing is published.

If the commits conflict with a new official release, the workflow fails too. Then rebase the branch by hand:

```sh
git fetch https://github.com/safing/portmaster 'refs/tags/v*:refs/tags/v*'
git switch fork
git rebase --onto v2.2.10 v2.2.9   # new version, old version
git push --force-with-lease
```

A commit that became part of the official version is dropped by the rebase. If it conflicts instead, skip it with `git rebase --skip`.

To add a change, cherry-pick its commits onto `fork` and push.
