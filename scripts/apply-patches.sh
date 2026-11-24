#!/bin/sh
# Apply each patches/<repo>.patch (the output of `git -C <repo> diff`) to the upstream clone
# <repo> next to scripts/ with git apply. Idempotent: a patch that is already applied (it
# reverse-applies cleanly) is skipped. Fails, before touching that clone, if a patch applies
# neither forward nor in reverse, e.g. a clone at another commit or half patched.
# Run it once on pristine 6.4.3 clones before scripts/build-all.sh.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)

for patch in "$root"/patches/*.patch; do
	repo=$(basename "$patch" .patch)
	if git -C "$root/$repo" apply --reverse --check "$patch" 2>/dev/null; then
		echo "$repo: already applied"
	elif git -C "$root/$repo" apply --check "$patch"; then
		git -C "$root/$repo" apply "$patch"
		echo "$repo: applied"
	else
		echo "$repo: $patch applies neither forward nor in reverse" >&2
		exit 1
	fi
done
