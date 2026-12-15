#!/usr/bin/env bash
# Ask the remote signer repo to sign the current code state, and save the stamp locally.
# Called by the solid-check skill after the developer confirms.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib.sh
. "$here/lib.sh"

die() { echo "ERROR: $*" >&2; exit 1; }

cd "$(git rev-parse --show-toplevel)" || die "not inside a git repository"

# 1. gh installed and authenticated
command -v gh >/dev/null 2>&1 || die "GitHub CLI 'gh' is not installed. See https://cli.github.com/"
gh auth status >/dev/null 2>&1 || die "'gh' is not authenticated. Run: gh auth login"

repo="$(skill_conf_get SIGNER_REPO || true)"
workflow="$(skill_conf_get SIGNER_WORKFLOW || true)"
ref="$(skill_conf_get SIGNER_REF || true)"
[ -n "$repo" ] && [ -n "$workflow" ] && [ -n "$ref" ] || die "SIGNER_REPO / SIGNER_WORKFLOW / SIGNER_REF missing in .skill-check.conf"
case "$repo" in *"<ORG>"*) die "Replace <ORG> in .skill-check.conf with the real organization name" ;; esac

# 2. Tree hash of the current code (untracked files included, real index untouched)
tree="$(skill_tree_worktree)" || die "could not compute the tree hash"

# 3. Unique request id (letters, digits, dashes only)
request_id="$(date +%Y%m%d%H%M%S)-${RANDOM}${RANDOM}"

# 4. Dispatch the signer workflow
echo "Requesting signature for tree $tree (request $request_id)..."
gh workflow run "$workflow" -R "$repo" --ref "$ref" -f "request_id=$request_id" -f "tree=$tree" \
  || die "could not dispatch $workflow on $repo (write access to the signer repo needed?)"

# 5. Dispatch is async: poll until the run with our display title shows up (~60s max)
interval="${SKILL_SIGN_POLL_INTERVAL:-5}"
run_id=""
attempt=0
while [ "$attempt" -lt 12 ]; do
  attempt=$((attempt + 1))
  run_id="$(gh run list -R "$repo" --workflow "$workflow" --limit 20 \
    --json databaseId,displayTitle \
    --jq ".[] | select(.displayTitle == \"skill-sign $request_id\") | .databaseId" 2>/dev/null | head -n 1 || true)"
  [ -n "$run_id" ] && break
  sleep "$interval"
done
[ -n "$run_id" ] || die "signer run 'skill-sign $request_id' did not appear within ~60s"

# 6. Wait for the run, then read the signature from its logs
echo "Signer run $run_id started, waiting for it to finish..."
gh run watch "$run_id" -R "$repo" --exit-status >/dev/null \
  || die "signer run failed or was not approved. See: gh run view $run_id -R $repo --log-failed"

sig="$(gh run view "$run_id" -R "$repo" --log 2>/dev/null \
  | sed -n 's/.*SKILL_CHECK_SIG=//p' \
  | tr -d '\r' \
  | sed 's/[[:space:]]*$//' \
  | grep -E '^[A-Za-z0-9+/]{86}==$' \
  | head -n 1 || true)"
[ -n "$sig" ] || die "no SKILL_CHECK_SIG found in the signer logs of run $run_id"

# 7. Save the stamp: line 1 = tree, line 2 = signature. Overwrites any previous stamp. Never committed.
stamp="$(skill_stamp_file)"
mkdir -p "$(dirname "$stamp")"
printf '%s\n%s\n' "$tree" "$sig" > "$stamp"

# 8. Next steps
echo
echo "Signed. Stamp saved in $stamp"
echo "Commit NOW (git add -A && git commit) and do not edit any file first."
echo "Any change after signing invalidates the stamp and you will have to sign again."
