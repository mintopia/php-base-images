#!/usr/bin/env bash
# pin sets $pin, which shellcheck cannot see
# shellcheck disable=SC2154
set -euo pipefail

root=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failed=0
fail() { echo "FAIL [$1]"; failed=1; }

# fake curl: prints "payload", counts calls, fails when $work/down exists
cat > "$work/curl" <<'SH'
#!/usr/bin/env bash
echo x >> "$WORK/calls"
[ ! -e "$WORK/down" ] || exit 22
printf payload
SH
chmod +x "$work/curl"
export PATH="$work:$PATH" WORK="$work"
want=$(printf payload | sha256sum | cut -d' ' -f1)

# shellcheck source=/dev/null
. "$root/pin.sh"

pin https://example.test/a.tar.gz
[ "$pin" = "$want" ] || fail "checksum is '$pin'"
pin https://example.test/a.tar.gz
[ "$(wc -l < "$work/calls")" -eq 1 ] || fail "second pin of the same URL fetched again"

touch "$work/down"
if out=$( (pin https://example.test/b.tar.gz; echo reached) 2>/dev/null) || [[ $out == *reached* ]]; then
	fail "failed download did not stop the script"
fi

[ "$failed" = 0 ] && echo "pin_test: ok"
exit "$failed"
