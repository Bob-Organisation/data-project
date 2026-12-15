#!/usr/bin/env bash
# Local end-to-end test: throwaway key pair, mocked signer (fake `gh`), real hooks,
# and the REAL verification script extracted from .github/workflows/skill-check.yml.
# Needs OpenSSL 3+ (Ed25519 with -rawin). macOS: brew install openssl@3
set -uo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
T="$(mktemp -d "${TMPDIR:-/tmp}/skill-check-test.XXXXXX")"
trap 'rm -rf "$T"' EXIT

pass=0
fail=0
check() { # check "name" <expected-rc> <actual-rc>
  if [ "$2" = "$3" ]; then pass=$((pass + 1)); echo "  ok   $1"
  else fail=$((fail + 1)); echo "  FAIL $1 (expected rc=$2, got rc=$3)"; fi
}
check_true() { # check_true "name" <command...>
  local name="$1"; shift
  if "$@"; then pass=$((pass + 1)); echo "  ok   $name"; else fail=$((fail + 1)); echo "  FAIL $name"; fi
}

# ---- OpenSSL 3 -------------------------------------------------------------------------
OPENSSL=""
for c in openssl /opt/homebrew/opt/openssl@3/bin/openssl /usr/local/opt/openssl@3/bin/openssl; do
  if command -v "$c" >/dev/null 2>&1 && "$c" version 2>/dev/null | grep -Eq '^OpenSSL 3'; then
    OPENSSL="$(command -v "$c")"; break
  fi
done
[ -n "$OPENSSL" ] || { echo "OpenSSL 3+ required (macOS: brew install openssl@3)" >&2; exit 2; }
mkdir -p "$T/ossl"
printf '#!/bin/sh\nexec "%s" "$@"\n' "$OPENSSL" > "$T/ossl/openssl"
chmod +x "$T/ossl/openssl"

# ---- throwaway key pair ------------------------------------------------------------------
"$OPENSSL" genpkey -algorithm ED25519 -out "$T/key.pem" 2>/dev/null
"$OPENSSL" pkey -in "$T/key.pem" -pubout -out "$T/pub.pem" 2>/dev/null

# ---- real workflow steps, extracted from the YAML ----------------------------------------
extract_step() { # extract_step <step-id> -> prints the `run: |` body of that step
  awk -v id="$1" '
    $0 ~ "^ +id: " id "$" { found = 1; next }
    found && /run: \|/ { grab = 1; next }
    grab {
      if ($0 ~ /^          /) { sub(/^          /, ""); print }
      else if ($0 ~ /^[[:space:]]*$/) { print "" }
      else { exit }
    }' "$SRC/.github/workflows/skill-check.yml"
}
extract_step gate > "$T/gate.sh"
extract_step verify > "$T/verify.sh"
[ -s "$T/gate.sh" ] && [ -s "$T/verify.sh" ] || { echo "could not extract workflow steps" >&2; exit 2; }

# ---- sandbox repo with the scripts, hooks and a fake `gh` --------------------------------
SB="$T/sandbox"
mkdir -p "$SB/scripts" "$T/bin" "$T/mock" "$T/rt"
cp -R "$SRC/scripts/skill-check" "$SB/scripts/skill-check"
cp -R "$SRC/.githooks" "$SB/.githooks"
printf 'SIGNER_REPO=acme/skill-signer\nSIGNER_WORKFLOW=skill-sign.yml\nSIGNER_REF=main\n' > "$SB/.skill-check.conf"
chmod +x "$SB"/.githooks/* "$SB"/scripts/skill-check/*.sh

cat > "$T/bin/gh" <<'EOF'
#!/usr/bin/env bash
# Fake gh: plays the signer repo locally.
M="$MOCK_DIR"
case "$1 $2" in
  "auth status") exit 0 ;;
  "workflow run")
    shift 2
    while [ $# -gt 0 ]; do
      case "$1" in
        -f) case "$2" in request_id=*) echo "${2#request_id=}" > "$M/req" ;; tree=*) echo "${2#tree=}" > "$M/tree" ;; esac; shift 2 ;;
        *) shift ;;
      esac
    done
    printf '%s' "skill-check:v1:$(cat "$M/tree")" > "$M/msg"
    "$OPENSSL" pkeyutl -sign -inkey "$MOCK_KEY" -rawin -in "$M/msg" -out "$M/sig.bin"
    "$OPENSSL" base64 -A -in "$M/sig.bin" > "$M/sig"
    ;;
  "run list")
    n=$(cat "$M/polls" 2>/dev/null || echo 0); echo $((n + 1)) > "$M/polls"
    [ "$n" -ge 1 ] && echo 4242   # first poll empty: exercises the retry loop
    ;;
  "run watch") exit 0 ;;
  "run view")
    echo "sign\tSign\t2026-01-01T00:00:00Z echo \"SKILL_CHECK_SIG=\${sig}\""
    echo "sign	Sign	2026-01-01T00:00:01Z SKILL_CHECK_SIG=$(cat "$M/sig")"
    ;;
esac
EOF
chmod +x "$T/bin/gh"

export MOCK_DIR="$T/mock" MOCK_KEY="$T/key.pem" OPENSSL SKILL_SIGN_POLL_INTERVAL=0

sb() { (cd "$SB" && PATH="$T/bin:$PATH" "$@"); }
sbq() { sb "$@" >"$T/out.log" 2>&1; }
verify() { # verify <sha>
  (cd "$SB" && PATH="$T/ossl:$PATH" HEAD_SHA="$1" PUBKEY="$(cat "$T/pub.pem")" RUNNER_TEMP="$T/rt" \
    bash -eo pipefail "$T/verify.sh") >"$T/verify.log" 2>&1
}
has_trailer() { [ -n "$(cd "$SB" && git log -1 --format='%(trailers:key=Skill-Check,valueonly)' | tr -d '[:space:]')" ]; }
stamp_exists() { [ -f "$SB/.git/skill-check/stamp" ]; }

cd "$SB" || exit 2
git init -q .
git config user.email test@example.com
git config user.name test
git config commit.gpgsign false
git config core.hooksPath .githooks
echo 'print("v1")' > app.py
git add -A
git commit -q -m "baseline" --no-verify

# ---- 1. signing + hooks + valid stamp ------------------------------------------------------
echo "== valid stamp verifies, hooks add the trailer and consume the stamp"
echo 'print("v2")' > app.py
echo 'print("new")' > untracked.py           # untracked files must be covered
sbq bash scripts/skill-check/sign.sh; check "sign.sh succeeds (incl. retry polling)" 0 $?
check_true "stamp created" stamp_exists
expected_tree="$(cd "$SB" && git add -A && git write-tree)"
check_true "stamp tree covers untracked files" test "$(sed -n 1p "$SB/.git/skill-check/stamp")" = "$expected_tree"
sbq git commit -q -m "feature"; check "commit succeeds" 0 $?
check_true "trailer added by prepare-commit-msg" has_trailer
check_true "stamp consumed by post-commit" test ! -f "$SB/.git/skill-check/stamp"
good_sha="$(cd "$SB" && git rev-parse HEAD)"
verify "$good_sha"; check "valid stamp verifies" 0 $?

# ---- 2. code change after signing ----------------------------------------------------------
echo "== code change after signing fails"
echo 'print("v3")' > "$SB/app.py"
sbq bash scripts/skill-check/sign.sh
echo 'print("v3 edited after signing")' > "$SB/app.py"
(cd "$SB" && git add -A)
sbq git commit -q -m "edited after sign"
check_true "no trailer when tree differs" test -z "$(has_trailer && echo y)"
check_true "dead stamp deleted with warning" test ! -f "$SB/.git/skill-check/stamp"
grep -q "Code changed since signing" "$T/out.log"; check "warning printed" 0 $?
verify "$(cd "$SB" && git rev-parse HEAD)"; check "edited code fails verification" 1 $?

echo "== forged trailer copied onto different code fails"
good_sig="$(cd "$SB" && git log -1 --format='%(trailers:key=Skill-Check,valueonly)' "$good_sha" | tr -d '[:space:]')"
echo 'print("evil")' > "$SB/app.py"
(cd "$SB" && git add -A && git commit -q --no-verify -m "forged" -m "Skill-Check: $good_sig")
verify "$(cd "$SB" && git rev-parse HEAD)"; check "forged trailer fails" 1 $?
grep -q "INVALID STAMP" "$T/verify.log"; check "reports invalid stamp" 0 $?

# ---- 3. missing trailer --------------------------------------------------------------------
echo "== missing trailer fails"
echo 'print("plain")' > "$SB/app.py"
(cd "$SB" && git add -A && git commit -q -m "plain commit")
check_true "no stamp -> no trailer (non-users unaffected)" test -z "$(has_trailer && echo y)"
verify "$(cd "$SB" && git rev-parse HEAD)"; check "missing trailer fails" 1 $?
grep -q "MISSING STAMP" "$T/verify.log"; check "reports missing stamp" 0 $?

# ---- 4. [skill] gating ---------------------------------------------------------------------
echo "== PR title gating"
GH_OUT="$T/gh_output"; : > "$GH_OUT"
PR_TITLE="Fix bug" GITHUB_OUTPUT="$GH_OUT" bash -eo pipefail "$T/gate.sh" >"$T/gate.log" 2>&1
check "title without [skill] exits 0" 0 $?
grep -q "Skill check not requested" "$T/gate.log"; check "prints 'Skill check not requested'" 0 $?
grep -q "required=false" "$GH_OUT"; check "required=false" 0 $?
: > "$GH_OUT"
PR_TITLE="[skill] Fix bug" GITHUB_OUTPUT="$GH_OUT" bash -eo pipefail "$T/gate.sh" >/dev/null 2>&1
grep -q "required=true" "$GH_OUT"; check "title with [skill] enforces" 0 $?

# ---- 5. partial commits keep the stamp -----------------------------------------------------
echo "== partial commit keeps the stamp, final commit consumes it"
echo 'a1' > "$SB/a.txt"; echo 'b1' > "$SB/b.txt"
sbq bash scripts/skill-check/sign.sh
(cd "$SB" && git add a.txt && git commit -q -m "part 1")
check_true "no trailer on partial commit" test -z "$(has_trailer && echo y)"
check_true "stamp kept after partial commit" stamp_exists
(cd "$SB" && git add -A && git commit -q -m "part 2")
check_true "trailer on the commit matching the signed tree" has_trailer
check_true "stamp consumed" test ! -f "$SB/.git/skill-check/stamp"
verify "$(cd "$SB" && git rev-parse HEAD)"; check "final commit verifies" 0 $?

echo
echo "passed: $pass  failed: $fail"
[ "$fail" -eq 0 ]
