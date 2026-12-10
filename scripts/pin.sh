# shellcheck shell=bash disable=SC2034
# Sourced by resolve-matrix.sh (needs bash 4, set -e, pipefail).
declare -A pinned

# pin <url>: sets $pin to the sha256 of the download, memoised per URL.
# Call it as a statement: a $(...) call would lose the memo and swallow the exit on a failed download.
pin() {
	if [ -z "${pinned[$1]:-}" ]; then
		pinned[$1]=$(curl -fsSL --retry 3 "$1" | sha256sum | cut -d' ' -f1) || { echo "download failed: $1" >&2; exit 1; }
	fi
	pin=${pinned[$1]}
}
