#!/usr/bin/env bash
#
# stamp-watermark.sh — Set or update the `omni_sha` frontmatter field on
# master-version doc pages.
#
# Usage:
#   ./scripts/stamp-watermark.sh <sha> <page-path> [<page-path>...]
#   ./scripts/stamp-watermark.sh <sha> --all
#
#   <sha>         Full 40-character commit SHA from the omni repo.
#   <page-path>   Path to a .mdx page, either absolute or relative to the
#                 omni-docs repo root. Must not live under any vX.Y.Z/
#                 directory.
#   --all         Stamp every master-version page listed under the "master"
#                 version in docs.json. Useful for bootstrap runs. Requires
#                 jq.
#
# What it does:
#   For each page, rewrites the YAML frontmatter so that:
#     - If `omni_sha:` already exists inside the frontmatter, its value is
#       replaced with <sha>.
#     - Otherwise, a new `omni_sha: <sha>` line is inserted just before the
#       closing `---` of the frontmatter.
#   The operation is idempotent: running it twice with the same arguments
#   produces the same result.
#
# What it refuses to do:
#   - Touch files under any vX.Y.Z/ directory (frozen release snapshots).
#   - Touch files without a leading `---` frontmatter block.
#

set -euo pipefail

DOCS_ROOT="$(cd "$(dirname "$0")/.." && pwd)"

if [[ $# -lt 2 ]]; then
  echo "Usage: $0 <sha> <page-path> [<page-path>...]" >&2
  exit 1
fi

SHA="$1"
shift

if [[ ! "$SHA" =~ ^[0-9a-f]{40}$ ]]; then
  echo "Error: <sha> must be a full 40-character lowercase hex commit SHA" >&2
  echo "       got: $SHA" >&2
  exit 1
fi

stamp_one() {
  local input="$1"
  local file

  if [[ "$input" = /* ]]; then
    file="$input"
  else
    file="$DOCS_ROOT/$input"
  fi

  if [[ ! -f "$file" ]]; then
    echo "Error: page not found: $file" >&2
    return 1
  fi

  local rel="${file#$DOCS_ROOT/}"
  if [[ "$rel" =~ ^v[0-9]+\.[0-9]+\.[0-9]+/ ]]; then
    echo "Error: refusing to stamp versioned snapshot: $rel" >&2
    return 1
  fi

  if [[ "$(head -n 1 "$file")" != "---" ]]; then
    echo "Error: $rel has no leading --- frontmatter block" >&2
    return 1
  fi

  local tmp
  tmp="$(mktemp)"

  awk -v sha="$SHA" '
    BEGIN { in_fm = 0; fm_end_seen = 0; stamped = 0 }
    /^---$/ {
      if (in_fm == 0) {
        in_fm = 1
        print
        next
      } else if (fm_end_seen == 0) {
        if (stamped == 0) {
          print "omni_sha: " sha
          stamped = 1
        }
        fm_end_seen = 1
        print
        next
      }
    }
    in_fm == 1 && fm_end_seen == 0 && /^omni_sha:/ {
      print "omni_sha: " sha
      stamped = 1
      next
    }
    { print }
  ' "$file" > "$tmp"

  if ! cmp -s "$file" "$tmp"; then
    mv "$tmp" "$file"
    echo "stamped: $rel"
  else
    rm -f "$tmp"
    echo "unchanged: $rel"
  fi
}

if [[ $# -eq 1 && "$1" == "--all" ]]; then
  if ! command -v jq &>/dev/null; then
    echo "Error: --all requires jq. Install it with: sudo apt install jq" >&2
    exit 1
  fi

  mapfile -t PAGES < <(
    jq -r '
      (
        if (.navigation.versions // null) == null then
          .navigation.groups[].pages[]
        else
          .navigation.versions[] | select(.version == "master") | .groups[].pages[]
        end
      ) | . + ".mdx"
    ' "$DOCS_ROOT/docs.json"
  )

  if [[ ${#PAGES[@]} -eq 0 ]]; then
    echo "Error: no master pages found in docs.json" >&2
    exit 1
  fi

  set -- "${PAGES[@]}"
fi

rc=0
for page in "$@"; do
  if ! stamp_one "$page"; then
    rc=1
  fi
done

exit "$rc"
