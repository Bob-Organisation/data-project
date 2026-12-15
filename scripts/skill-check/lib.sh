#!/usr/bin/env bash
# Shared helpers for the skill-check scripts and git hooks.
# Meant to be sourced. Portable: macOS, Linux, Git Bash (no GNU-only flags).

# skill_conf_get KEY -> value from .skill-check.conf (plain KEY=VALUE parsing, never sourced)
skill_conf_get() {
  local root conf
  root="$(git rev-parse --show-toplevel)" || return 1
  conf="$root/.skill-check.conf"
  [ -f "$conf" ] || return 1
  sed -n "s/^$1=//p" "$conf" | head -n 1 | tr -d '\r'
}

# Path of the (never committed) stamp file, inside the git dir.
skill_stamp_file() {
  printf '%s/skill-check/stamp' "$(git rev-parse --git-dir)"
}

# Tree hash of the working tree INCLUDING untracked, non-ignored files.
# Works on a temporary copy of the index; the real index is never touched.
skill_tree_worktree() {
  local idx tmp tree
  idx="${GIT_INDEX_FILE:-$(git rev-parse --git-path index)}"
  tmp="$(mktemp "${TMPDIR:-/tmp}/skill-index.XXXXXX")" || return 1
  if [ -f "$idx" ]; then
    # cp -p keeps the index mtime: a fresh mtime would defeat git's "racily clean" protection
    # and a same-size edit made in the same second as the last git write could be missed.
    cp -p "$idx" "$tmp" || { rm -f "$tmp"; return 1; }
  else
    rm -f "$tmp" # no index yet: let git create a fresh one at this path
  fi
  tree="$(GIT_INDEX_FILE="$tmp" git add -A >/dev/null && GIT_INDEX_FILE="$tmp" git write-tree)" || {
    rm -f "$tmp"
    return 1
  }
  rm -f "$tmp"
  printf '%s\n' "$tree"
}
