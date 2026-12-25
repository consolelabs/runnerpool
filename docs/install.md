# Install Runnerpool

Runnerpool runs on Macs with Apple silicon and on Linux (`amd64` and `arm64`). The short version is in the [README](../README.md).

No Windows build and no `.deb`, `.rpm` or AUR package is published yet. [`install.ps1`](../deploy/install/install.ps1) is ready for the first Windows release and has nothing to download today.

## Installer script (macOS and Linux)

`install.sh` downloads the release archive and `SHA256SUMS.txt`, verifies the checksum, and only then installs. It never uses sudo.

```sh
curl -fsSL https://raw.githubusercontent.com/consolelabs/runnerpool/main/deploy/install/install.sh -o install-runnerpool.sh
sh install-runnerpool.sh --dry-run
sh install-runnerpool.sh
runnerpool version
```

It installs `runnerpool` into `/usr/local/bin` when that folder is writable, else into `~/.local/bin`. Release 0.9.1 is this one file; for older releases it also puts the pool helpers in `~/.local/libexec`. Options: `--version <tag>`, `--install-dir <dir>`, `--libexec-dir <dir>`.

## Homebrew

```sh
brew install consolelabs/tap/runnerpool           # the command line, macOS and Linux
brew install --cask consolelabs/tap/runnerpool    # the Mac app, which brings the command line too
```

Install one of the two on a Mac, because both provide the `runnerpool` command. Homebrew can be a version behind the [releases page](https://github.com/consolelabs/runnerpool/releases): compare it with `runnerpool version`.

## Mac app from the DMG

1. Download `runnerpool_<version>_desktop_darwin_aarch64.dmg` and `SHA256SUMS.txt` from the [latest release](https://github.com/consolelabs/runnerpool/releases/latest).
2. In the download folder, run `shasum -a 256 -c SHA256SUMS.txt --ignore-missing`.
3. Open the DMG and drag Runnerpool to Applications.

Releases are signed and notarized, so macOS opens the app without a warning. A release candidate may be unsigned and says so in its notes.

## Release archive by hand

1. Download the archive for your system plus `SHA256SUMS.txt` from the [latest release](https://github.com/consolelabs/runnerpool/releases/latest).
2. Verify the checksum before you extract (see [SECURITY.md](../SECURITY.md#verifying-release-artifacts)):

```sh
shasum -a 256 -c SHA256SUMS.txt --ignore-missing    # on Linux: sha256sum -c SHA256SUMS.txt --ignore-missing
```

3. Extract it and put `runnerpool` in a folder on your `PATH`:

```sh
tar -xzf runnerpool_<version>_darwin_arm64.tar.gz
./runnerpool version
```

Each release also has CycloneDX and SPDX files that list what is inside it.

## Update

`runnerpool update --check` tells you if there is a newer release. `runnerpool update` installs it, with a checksum check and a way back. It never runs on its own.

## Next

`runnerpool init`, `runnerpool doctor`, `runnerpool up`: see [Run your first job](../README.md#run-your-first-job).
