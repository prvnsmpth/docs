#!/usr/bin/env bash
#
# release-docs.sh — Snapshot current docs as a new versioned release.
#
# Usage:
#   ./scripts/release-docs.sh v0.1.4
#
# What it does:
#   1. Extracts the current "master" page list from docs.json
#   2. Copies those pages into a <version>/ directory (frozen snapshot)
#   3. Rewrites internal links in the snapshot to stay within the version
#   4. Updates docs.json: replaces the old latest version with the new one
#   5. Removes the old version directory
#

set -euo pipefail

DOCS_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DOCS_JSON="$DOCS_ROOT/docs.json"

# --- Validate input ---

if [[ $# -ne 1 ]]; then
  echo "Usage: $0 <version>"
  echo "  e.g. $0 v0.1.4"
  exit 1
fi

NEW_VERSION="$1"

if [[ ! "$NEW_VERSION" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Error: Version must match pattern vX.Y.Z (e.g. v0.1.4)"
  exit 1
fi

# Check for required tools
if ! command -v jq &>/dev/null; then
  echo "Error: jq is required but not installed. Install it with: sudo apt install jq"
  exit 1
fi

# --- Detect old version ---

OLD_VERSION=$(jq -r '.navigation.versions[] | select(.default == true) | .version' "$DOCS_JSON")

if [[ -z "$OLD_VERSION" ]]; then
  echo "Error: Could not find current default version in docs.json"
  exit 1
fi

if [[ "$NEW_VERSION" == "$OLD_VERSION" ]]; then
  echo "Error: New version ($NEW_VERSION) is the same as the current version ($OLD_VERSION)"
  exit 1
fi

echo "Releasing docs: $OLD_VERSION -> $NEW_VERSION"

# --- Extract master pages from docs.json ---

PAGES=$(jq -r '
  .navigation.versions[]
  | select(.version == "master")
  | .groups[].pages[]
' "$DOCS_JSON")

if [[ -z "$PAGES" ]]; then
  echo "Error: No pages found under the 'master' version in docs.json"
  exit 1
fi

# --- Create snapshot directory and copy pages ---

echo "Copying pages to $NEW_VERSION/..."

while IFS= read -r page; do
  src="$DOCS_ROOT/${page}.mdx"
  dest="$DOCS_ROOT/${NEW_VERSION}/${page}.mdx"

  if [[ ! -f "$src" ]]; then
    echo "  WARNING: $src not found, skipping"
    continue
  fi

  mkdir -p "$(dirname "$dest")"
  cp "$src" "$dest"
done <<< "$PAGES"

# --- Rewrite internal links in the snapshot ---

echo "Rewriting internal links..."

# Collect all top-level path prefixes used in the page list (e.g. deployment, connectors, admin)
# plus standalone pages (quickstart, architecture, index)
PREFIXES=$(echo "$PAGES" | sed 's|/.*||' | sort -u)

find "$DOCS_ROOT/$NEW_VERSION" -name "*.mdx" -print0 | while IFS= read -r -d '' file; do
  while IFS= read -r prefix; do
    # href="/prefix/..." -> href="/version/prefix/..."
    sed -i "s|href=\"/${prefix}/|href=\"/${NEW_VERSION}/${prefix}/|g" "$file"
    # [text](/prefix/...) -> [text](/version/prefix/...)
    sed -i "s|](/${prefix}/|](/${NEW_VERSION}/${prefix}/|g" "$file"
    # href="/prefix" (exact, e.g. /quickstart) -> href="/version/prefix"
    sed -i "s|href=\"/${prefix}\"|href=\"/${NEW_VERSION}/${prefix}\"|g" "$file"
    # [text](/prefix) (exact) -> [text](/version/prefix)
    sed -i "s|](/${prefix})|](/${NEW_VERSION}/${prefix})|g" "$file"
  done <<< "$PREFIXES"
done

# --- Update docs.json ---

echo "Updating docs.json..."

# Build the new versioned navigation:
# 1. Take the master groups, prefix all page paths with the new version -> new latest version entry
# 2. Keep the master version as-is
# 3. Drop the old versioned entry
TMPFILE=$(mktemp)

jq --arg new "$NEW_VERSION" --arg old "$OLD_VERSION" '
  # Get the master groups
  (.navigation.versions[] | select(.version == "master") | .groups) as $master_groups |

  # Build new version entry with prefixed pages
  {
    version: $new,
    tag: "Latest",
    default: true,
    groups: [
      $master_groups[] | {
        group: .group,
        pages: [.pages[] | "\($new)/\(.)"]
      }
    ]
  } as $new_entry |

  # Keep only the master version, prepend the new entry
  .navigation.versions = [
    $new_entry,
    (.navigation.versions[] | select(.version == "master"))
  ]
' "$DOCS_JSON" > "$TMPFILE"

mv "$TMPFILE" "$DOCS_JSON"

# --- Remove old version directory ---

if [[ -d "$DOCS_ROOT/$OLD_VERSION" ]]; then
  echo "Removing old version directory: $OLD_VERSION/"
  rm -rf "$DOCS_ROOT/$OLD_VERSION"
fi

# --- Summary ---

PAGE_COUNT=$(echo "$PAGES" | wc -l)
echo ""
echo "Done! Released $NEW_VERSION"
echo "  - Snapshot: $NEW_VERSION/ ($PAGE_COUNT pages)"
echo "  - Old version removed: $OLD_VERSION/"
echo "  - docs.json updated: $NEW_VERSION (Latest, default) + master (Development)"
echo ""
echo "Next steps:"
echo "  1. Review the changes: git diff"
echo "  2. Commit: git add -A && git commit -m 'Release docs $NEW_VERSION'"
