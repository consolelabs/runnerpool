#!/usr/bin/env sh
# Install the runnerpool command on Linux or macOS (Apple silicon).
#
#   sh install.sh [--version <tag>] [--install-dir <dir>] [--libexec-dir <dir>] [--dry-run]
#   sh install.sh --from-source [src_dir] [--install-dir <dir>] [--libexec-dir <dir>] [--dry-run]
#
# It downloads SHA256SUMS.txt and the matching release archive, checks the
# SHA-256, and only then installs. It never uses sudo.
#
# Environment:
#   RUNNERPOOL_RELEASE_BASE_URL  folder that holds the release files
#   RUNNERPOOL_BIN_DIR           where to put user commands (alias: RUNNERPOOL_INSTALL_DIR)
#   RUNNERPOOL_INSTALL_DIR       where to put the command
#   RUNNERPOOL_LIBEXEC_DIR       where to put pool helper binaries (default: ~/.local/libexec)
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

  --version <tag>          install this release, for example v0.2.0 (default: latest)
  --from-source [src_dir]  build and install from a local Go source checkout (default: .)
  --install-dir <dir>      where to put runnerpool (default: RUNNERPOOL_BIN_DIR or
                           RUNNERPOOL_INSTALL_DIR, else /usr/local/bin if writable,
                           else ~/.local/bin)
  --libexec-dir <dir>      where to put pool helper binaries (default: RUNNERPOOL_LIBEXEC_DIR
                           or ~/.local/libexec)
  --dry-run                show what would happen; download, build, and write nothing
  -h, --help               show this help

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

default_libexec_dir() {
	[ -n "${HOME:-}" ] || fail "HOME is not set; pass --libexec-dir"
	printf '%s' "${HOME}/.local/libexec"
}

install_binary_atomic() {
	src="$1"
	dest_dir="$2"
	name="$3"
	mkdir -p "${dest_dir}" || fail "cannot create ${dest_dir}"
	[ ! -d "${dest_dir}/${name}" ] || fail "${dest_dir}/${name} is a folder"
	STAGED="${dest_dir}/.${name}.new.$$"
	cp "${src}" "${STAGED}" || fail "cannot write to ${dest_dir}; pass --install-dir or --libexec-dir"
	chmod 755 "${STAGED}"
	mv -f "${STAGED}" "${dest_dir}/${name}"
	STAGED=""
}

install_from_source() {
	src_dir="$1"
	install_dir="$2"
	libexec_dir="$3"
	dry_run="$4"

	[ -d "${src_dir}" ] || fail "source directory not found: ${src_dir}"
	[ -f "${src_dir}/go.mod" ] || fail "go.mod not found in ${src_dir}"
	command -v go >/dev/null 2>&1 || fail "go toolchain is required for --from-source"

	say "Mode:        from-source (${src_dir})"
	say "Bin dir:     ${install_dir}"
	say "Libexec dir: ${libexec_dir}"
	if [ "${dry_run}" -eq 1 ]; then
		say "Dry run: nothing was built or written."
		return 0
	fi

	trap cleanup EXIT
	trap 'exit 130' INT
	trap 'exit 143' TERM
	TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/runnerpool-src-install.XXXXXX")"

	for bin in runnerpool runnerpool-hub runnerpool-vmgw; do
		if [ -d "${src_dir}/cmd/${bin}" ]; then
			(cd "${src_dir}" && go build -o "${TMP_DIR}/${bin}" "./cmd/${bin}") ||
				fail "go build failed for ./cmd/${bin}"
			install_binary_atomic "${TMP_DIR}/${bin}" "${install_dir}" "${bin}"
			say "Installed:   ${install_dir}/${bin}"
		fi
	done

	for bin in runnerpool-linux-bin runnerpool-macos-bin; do
		if [ -d "${src_dir}/cmd/${bin}" ]; then
			(cd "${src_dir}" && go build -o "${TMP_DIR}/${bin}" "./cmd/${bin}") ||
				fail "go build failed for ./cmd/${bin}"
			install_binary_atomic "${TMP_DIR}/${bin}" "${libexec_dir}" "${bin}"
			say "Installed:   ${libexec_dir}/${bin}"
		fi
	done

	case ":${PATH}:" in
	*":${install_dir}:"*) ;;
	*) say "Add ${install_dir} to your PATH to run it by name." ;;
	esac
	say "Next:        runnerpool init, then runnerpool up"
}

main() {
	version=""
	install_dir="${RUNNERPOOL_BIN_DIR:-${RUNNERPOOL_INSTALL_DIR:-}}"
	libexec_dir="${RUNNERPOOL_LIBEXEC_DIR:-}"
	from_source=0
	source_dir="."
	dry_run=0
	while [ "$#" -gt 0 ]; do
		case "$1" in
		--version)
			[ "$#" -ge 2 ] && [ -n "$2" ] || fail "--version needs a tag"
			version="$2"
			shift 2
			;;
		--from-source)
			from_source=1
			if [ "$#" -ge 2 ]; then
				case "$2" in
				-*) shift ;;
				*)
					source_dir="$2"
					shift 2
					;;
				esac
			else
				shift
			fi
			;;
		--install-dir)
			[ "$#" -ge 2 ] && [ -n "$2" ] || fail "--install-dir needs a folder"
			install_dir="$2"
			shift 2
			;;
		--libexec-dir)
			[ "$#" -ge 2 ] && [ -n "$2" ] || fail "--libexec-dir needs a folder"
			libexec_dir="$2"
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

	if [ "${from_source}" -eq 1 ]; then
		if [ -z "${install_dir}" ]; then
			[ -n "${HOME:-}" ] || fail "HOME is not set; pass --install-dir"
			install_dir="${HOME}/.local/bin"
		fi
		[ -n "${libexec_dir}" ] || libexec_dir="$(default_libexec_dir)"
		install_from_source "${source_dir}" "${install_dir}" "${libexec_dir}" "${dry_run}"
		return 0
	fi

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
	[ -n "${libexec_dir}" ] || libexec_dir="$(default_libexec_dir)"

	say "System:      ${SYSTEM} (${OS}/${ARCH})"
	say "Download:    ${base_url}"
	say "Version:     ${tag:-latest}"
	say "Install to:  ${install_dir}/runnerpool"
	say "Libexec dir: ${libexec_dir}"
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
	tar -xzf "${TMP_DIR}/${asset}" -C "${TMP_DIR}/unpacked" ||
		fail "could not unpack ${asset}"
	binary="${TMP_DIR}/unpacked/runnerpool"
	[ -f "${binary}" ] && [ ! -L "${binary}" ] || fail "runnerpool in the archive is not a plain file"

	install_binary_atomic "${binary}" "${install_dir}" "runnerpool"
	say "Installed:   ${install_dir}/runnerpool"

	for helper in runnerpool-linux-bin runnerpool-macos-bin; do
		helper_path="${TMP_DIR}/unpacked/${helper}"
		if [ -f "${helper_path}" ] && [ ! -L "${helper_path}" ]; then
			install_binary_atomic "${helper_path}" "${libexec_dir}" "${helper}"
			say "Installed:   ${libexec_dir}/${helper}"
		fi
	done
	case ":${PATH}:" in
	*":${install_dir}:"*) ;;
	*) say "Add ${install_dir} to your PATH to run it by name." ;;
	esac
	say "Next:        runnerpool init, then runnerpool up"
}

main "$@"
