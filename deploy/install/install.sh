#!/usr/bin/env sh
# Install the runnerpool command on Linux or macOS (Apple silicon).
#
#   sh install.sh [--version <tag>] [--install-dir <dir>] [--dry-run]
#
# It downloads SHA256SUMS.txt and the matching release archive, checks the
# SHA-256, and only then installs. It never uses sudo.
#
# Environment:
#   RUNNERPOOL_RELEASE_BASE_URL  folder that holds the release files
#   RUNNERPOOL_INSTALL_DIR       where to put the command
#
# Plain POSIX sh: "curl ... | sh" runs dash on Debian and Ubuntu. Everything is
# inside functions and main runs on the last line, so a cut-off download runs
# nothing.
set -eu

RELEASES_URL="https://github.com/consolelabs/runnerpool/releases"
TMP_DIR=""
STAGED=""

say() { printf '%s\n' "$*"; }
fail() {
	printf 'install.sh: %s\n' "$*" >&2
	exit 1
}

cleanup() {
	if [ -n "${STAGED}" ]; then rm -f "${STAGED}"; fi
	if [ -n "${TMP_DIR}" ]; then rm -rf "${TMP_DIR}"; fi
}

usage() {
	cat <<'EOF'
Install the runnerpool command on Linux or macOS (Apple silicon).

Usage: install.sh [options]

  --version <tag>      install this release, for example v0.2.0 (default: latest)
  --install-dir <dir>  where to put runnerpool (default: RUNNERPOOL_INSTALL_DIR,
                       else /usr/local/bin if writable, else ~/.local/bin)
  --dry-run            show what would happen; download and write nothing
  -h, --help           show this help

RUNNERPOOL_RELEASE_BASE_URL sets where the release files are downloaded from.
EOF
}

detect_platform() {
	case "$(uname -s)" in
	Linux) OS="linux" ;;
	Darwin) OS="darwin" ;;
	*) fail "unsupported system $(uname -s); on Windows use install.ps1" ;;
	esac
	case "$(uname -m)" in
	x86_64 | amd64) ARCH="amd64" ;;
	aarch64 | arm64) ARCH="arm64" ;;
	*) fail "unsupported processor $(uname -m)" ;;
	esac
	if [ "${OS}" = "darwin" ]; then
		# A shell under Rosetta reports x86_64 on an Apple silicon Mac.
		if [ "$(sysctl -n hw.optional.arm64 2>/dev/null || true)" = "1" ]; then
			ARCH="arm64"
		fi
		[ "${ARCH}" = "arm64" ] || fail "macOS needs Apple silicon (arm64)"
	fi
}

# describe_system names the system for the person reading the output.
describe_system() {
	if [ "${OS}" = "darwin" ]; then
		SYSTEM="macOS"
		return 0
	fi
	os_release="${RUNNERPOOL_OS_RELEASE:-/etc/os-release}"
	id=""
	like=""
	if [ -r "${os_release}" ]; then
		# Read KEY=VALUE lines without running them.
		id="$(sed -n 's/^ID=//p' "${os_release}" | tr -d "\"'" | tr '[:upper:]' '[:lower:]')"
		like="$(sed -n 's/^ID_LIKE=//p' "${os_release}" | tr -d "\"'" | tr '[:upper:]' '[:lower:]')"
	fi
	if [ "${id}" = "omarchy" ] || [ -d "${HOME:-/nonexistent}/.local/share/omarchy" ]; then
		SYSTEM="Omarchy (Arch Linux)"
		return 0
	fi
	case " ${id} ${like} " in
	*" arch "*) SYSTEM="Arch Linux" ;;
	*" ubuntu "* | *" debian "*) SYSTEM="Ubuntu or Debian" ;;
	*" fedora "*) SYSTEM="Fedora" ;;
	*) SYSTEM="Linux" ;;
	esac
}

# check_url allows https, and plain http only for this machine (tests, mirrors).
check_url() {
	case "$1" in
	https://*) ;;
	http://127.0.0.1:* | http://localhost:*) ;;
	*) fail "refusing a download address that is not https: $1" ;;
	esac
}

fetch() {
	if command -v curl >/dev/null 2>&1; then
		case "$1" in
		https://*) curl -fsSL --proto '=https' --proto-redir '=https' -o "$2" "$1" ;;
		*) curl -fsSL -o "$2" "$1" ;;
		esac
	elif command -v wget >/dev/null 2>&1; then
		wget -q -O "$2" "$1"
	else
		fail "need curl or wget"
	fi
}

sha256_of() {
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum "$1" | awk '{ print $1 }'
	elif command -v shasum >/dev/null 2>&1; then
		shasum -a 256 "$1" | awk '{ print $1 }'
	elif command -v openssl >/dev/null 2>&1; then
		openssl dgst -sha256 -r "$1" | awk '{ print $1 }'
	else
		fail "need sha256sum, shasum or openssl to check the download"
	fi
}

# pick_asset prints "<hash> <file>" lines of SHA256SUMS.txt that fit this host.
pick_asset() {
	awk -v suffix="_${OS}_${ARCH}.tar.gz" -v want="$2" '
		{ sub(/\r$/, ""); name = $2; sub(/^\*/, "", name) }
		want != "" { if (name == want) print $1, name; next }
		index(name, "runnerpool_") == 1 && length(name) > length(suffix) &&
			substr(name, length(name) - length(suffix) + 1) == suffix { print $1, name }
	' "$1"
}

default_install_dir() {
	if [ -d /usr/local/bin ] && [ -w /usr/local/bin ]; then
		printf '%s' /usr/local/bin
	else
		[ -n "${HOME:-}" ] || fail "HOME is not set; pass --install-dir"
		printf '%s' "${HOME}/.local/bin"
	fi
}

main() {
	version=""
	install_dir="${RUNNERPOOL_INSTALL_DIR:-}"
	dry_run=0
	while [ "$#" -gt 0 ]; do
		case "$1" in
		--version)
			[ "$#" -ge 2 ] && [ -n "$2" ] || fail "--version needs a tag"
			version="$2"
			shift 2
			;;
		--install-dir)
			[ "$#" -ge 2 ] && [ -n "$2" ] || fail "--install-dir needs a folder"
			install_dir="$2"
			shift 2
			;;
		--dry-run)
			dry_run=1
			shift
			;;
		-h | --help)
			usage
			return 0
			;;
		*)
			usage >&2
			fail "unknown option: $1"
			;;
		esac
	done

	want=""
	tag=""
	if [ -n "${version}" ]; then
		tag="v${version#v}"
		case "${tag}" in
		*[!A-Za-z0-9.-]*) fail "invalid version: ${version}" ;;
		esac
	fi

	detect_platform
	describe_system

	base_url="${RUNNERPOOL_RELEASE_BASE_URL:-}"
	if [ -z "${base_url}" ]; then
		if [ -n "${tag}" ]; then
			base_url="${RELEASES_URL}/download/${tag}"
		else
			base_url="${RELEASES_URL}/latest/download"
		fi
	fi
	base_url="${base_url%/}"
	check_url "${base_url}"
	if [ -n "${tag}" ]; then
		want="runnerpool_${tag#v}_${OS}_${ARCH}.tar.gz"
	fi
	[ -n "${install_dir}" ] || install_dir="$(default_install_dir)"

	say "System:      ${SYSTEM} (${OS}/${ARCH})"
	say "Download:    ${base_url}"
	say "Version:     ${tag:-latest}"
	say "Install to:  ${install_dir}/runnerpool"
	if [ "${dry_run}" -eq 1 ]; then
		say "Dry run: nothing was downloaded or written."
		return 0
	fi

	trap cleanup EXIT
	trap 'exit 130' INT
	trap 'exit 143' TERM
	TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/runnerpool-install.XXXXXX")"

	fetch "${base_url}/SHA256SUMS.txt" "${TMP_DIR}/SHA256SUMS.txt" ||
		fail "could not download SHA256SUMS.txt from ${base_url}"
	line="$(pick_asset "${TMP_DIR}/SHA256SUMS.txt" "${want}")"
	[ -n "${line}" ] || fail "SHA256SUMS.txt lists no archive for ${OS}/${ARCH} ${tag}"
	[ "$(printf '%s\n' "${line}" | wc -l | tr -d ' ')" = "1" ] ||
		fail "SHA256SUMS.txt lists more than one archive for ${OS}/${ARCH}; pass --version"
	expected="${line%% *}"
	asset="${line#* }"
	case "${asset}" in
	*[!A-Za-z0-9._-]*) fail "unexpected file name in SHA256SUMS.txt: ${asset}" ;;
	esac

	fetch "${base_url}/${asset}" "${TMP_DIR}/${asset}" || fail "could not download ${asset}"
	actual="$(sha256_of "${TMP_DIR}/${asset}")"
	if [ "${actual}" != "${expected}" ]; then
		fail "CHECKSUM MISMATCH for ${asset}: expected ${expected}, got ${actual}. Nothing was installed."
	fi
	say "Checksum:    OK (${asset})"

	mkdir "${TMP_DIR}/unpacked"
	tar -xzf "${TMP_DIR}/${asset}" -C "${TMP_DIR}/unpacked" runnerpool ||
		fail "the archive holds no runnerpool file"
	binary="${TMP_DIR}/unpacked/runnerpool"
	[ -f "${binary}" ] && [ ! -L "${binary}" ] || fail "runnerpool in the archive is not a plain file"

	mkdir -p "${install_dir}" || fail "cannot create ${install_dir}"
	[ ! -d "${install_dir}/runnerpool" ] || fail "${install_dir}/runnerpool is a folder"
	STAGED="${install_dir}/.runnerpool.new.$$"
	cp "${binary}" "${STAGED}" || fail "cannot write to ${install_dir}; pass --install-dir"
	chmod 755 "${STAGED}"
	mv -f "${STAGED}" "${install_dir}/runnerpool"
	STAGED=""

	say "Installed:   ${install_dir}/runnerpool"
	case ":${PATH}:" in
	*":${install_dir}:"*) ;;
	*) say "Add ${install_dir} to your PATH to run it by name." ;;
	esac
	say "Next:        runnerpool init, then runnerpool up"
}

main "$@"
