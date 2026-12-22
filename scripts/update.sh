#!/usr/bin/env bash
# Applies the new edids-app-v*.patch files from the Windows Downloads folder, then rebuilds and restarts.
# Usage: make update            (or: PATCH_DIR=/some/folder make update)
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -d .git/rebase-apply ]]; then echo "A patch is half applied. Run: git am --abort"; exit 1; fi

shopt -s nullglob
if [[ -n "${PATCH_DIR:-}" ]]; then files=("$PATCH_DIR"/edids-app-v*.patch); else files=(/mnt/c/Users/*/Downloads/edids-app-v*.patch); fi
new=0
while IFS= read -r f; do
  [[ -n "$f" ]] || continue
  # a patch is known by the subject of its first commit
  subject=$(git mailinfo /dev/null /dev/null < "$f" | sed -n 's/^Subject: //p')
  # (no grep -q: it would stop git log early, which pipefail reports as an error)
  if git log --format=%s | grep -xF -- "$subject" >/dev/null; then continue; fi
  echo "Applying $(basename "$f")"
  git am "$f" || { git am --abort; echo "$(basename "$f") does not fit here. Nothing from it was applied."; exit 1; }
  new=$((new + 1))
done < <(printf '%s\n' "${files[@]}" | sort -V)
echo "New patches applied: $new"
[[ -n "${SKIP_BUILD:-}" ]] || make build up preview
