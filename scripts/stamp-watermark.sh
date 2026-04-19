#!/usr/bin/env bash
#
# stamp-watermark.sh — Write the repo-wide watermark to `.omni-sha` at the
# omni-docs root. One SHA governs every master-version page.
#
# Usage:
#   ./scripts/stamp-watermark.sh <sha>
#
#   <sha>  Full 40-character commit SHA from the omni repo.
#
# What it does:
#   Writes `<sha>\n` to `<docs-root>/.omni-sha`, creating or overwriting the
#   file. The operation is idempotent.
#
# What it refuses to do:
#   - Accept anything that doesn't look like a 40-char lowercase hex SHA.
#

set -euo pipefail

DOCS_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WATERMARK_FILE="$DOCS_ROOT/.omni-sha"

if [[ $# -ne 1 ]]; then
  echo "Usage: $0 <sha>" >&2
  exit 1
fi

SHA="$1"

if [[ ! "$SHA" =~ ^[0-9a-f]{40}$ ]]; then
  echo "Error: <sha> must be a full 40-character lowercase hex commit SHA" >&2
  echo "       got: $SHA" >&2
  exit 1
fi

if [[ -f "$WATERMARK_FILE" ]] && [[ "$(cat "$WATERMARK_FILE")" == "$SHA" ]]; then
  echo "unchanged: .omni-sha already at $SHA"
  exit 0
fi

printf '%s\n' "$SHA" > "$WATERMARK_FILE"
echo "stamped: .omni-sha -> $SHA"
