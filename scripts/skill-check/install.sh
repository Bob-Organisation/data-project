#!/usr/bin/env bash
# One-time setup: enable the skill-check git hooks for this clone.
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"

git config core.hooksPath .githooks
chmod +x .githooks/* scripts/skill-check/*.sh

echo "Skill-check hooks enabled (core.hooksPath=.githooks)."
echo "They only act when a signing stamp exists, so normal commits are unaffected."
