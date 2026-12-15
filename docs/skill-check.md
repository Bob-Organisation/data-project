# SOLID skill check (opt-in signature)

Developers can have their code reviewed locally by the `solid-check` Copilot skill. When it
passes, the code can be **signed** by a separate repo (`<ORG>/skill-signer`) that holds the
private key. The signature travels in a commit trailer (`Skill-Check: <base64>`) and the
`skill-check` GitHub Actions workflow verifies it with the public key.

It is **opt-in**: the check is only enforced when the PR title contains `[skill]`. Otherwise
the check passes immediately.

How it works: the signed message is `skill-check:v1:<tree>` where `<tree>` is the git tree
hash of the code. Any change to any file changes the tree and invalidates the signature.
Commit messages are not part of the tree, so adding the trailer does not break it.

## Developer setup (once)

1. `gh auth login`
2. Make sure you have **write access** to `<ORG>/skill-signer` (needed to dispatch the signer).
3. Enable the hooks in your clone: `bash scripts/skill-check/install.sh`
4. Make sure the `upstream` remote points to the main repo
   (`git remote add upstream <main-repo-url>`).

Requirements on your machine: `git`, `bash`, `gh`, GitHub Copilot. No openssl.

## Developer flow

1. Code on your fork branch.
2. Run the `solid-check` skill in Copilot. Fix blocking findings and re-run.
3. When it asks `Sign this version for the PR? [y/N]`, answer `y`. It runs
   `scripts/skill-check/sign.sh`, which asks the signer repo to sign and stores a stamp in
   `.git/skill-check/stamp` (never committed).
4. **Commit now, without editing any file first**: `git add -A && git commit -m "..."`.
   A hook adds the `Skill-Check:` trailer and consumes the stamp.
5. Push to your fork, open the PR to `master` with a title like `[skill] My change`.

Notes:
- Stage everything (`git add -A`): the signature covers untracked files too, so the commit's
  tree must equal the signed tree.
- Several commits are fine as long as the final commit contains the whole signed state; the
  trailer is added on the commit whose tree matches. It must be the PR **head** commit.
- If you change code after signing, the stamp is dropped with a warning. Sign again.

## Admin setup

### 1. Key pair (Ed25519, OpenSSL 3+)

```bash
openssl genpkey -algorithm ED25519 -out skill-sign.key.pem
openssl pkey -in skill-sign.key.pem -pubout -out skill-sign.pub.pem
```

Keep the private key out of any repo and delete the local copy once stored as a secret.

### 2. Signer repo `<ORG>/skill-signer`

- Copy `signer/.github/workflows/skill-sign.yml` of this repo to the same path in the signer repo (`main`).
- Settings -> Environments -> new environment `signing`:
  - Deployment branches and tags: **Selected branches and tags** -> only `main`
    (no tags, no other branch).
  - Environment secret `SKILL_SIGN_PRIVATE_KEY` = full contents of `skill-sign.key.pem`
    (including the BEGIN/END lines).
- Branch protection (or ruleset) on `main`:
  - Require a pull request with approval, including from an admin/code owner.
  - Apply to administrators too (do not allow bypass).
  - Block force pushes and deletions.
- Give the developers write access (they need to dispatch workflows) but not admin.

### 3. This repo

- Settings -> Secrets and variables -> Actions -> **Variables** -> new variable
  `SKILL_CHECK_PUBLIC_KEY` = contents of `skill-sign.pub.pem` (PEM).
- Replace `<ORG>` in `.skill-check.conf`.
- Branch protection on `master`: require status check **`skill-check`**.

### Security notes

- The workflow uses `pull_request_target`, so it runs with this repo's context on fork code.
  It only reads git metadata of the PR head (`git log`, `git rev-parse`) and never runs
  anything from the PR. Keep it that way when editing it.
- The private key is only available to runs of the signer workflow on `main`. Whoever can
  merge to the signer `main` can sign anything, hence the PR + admin approval rule.

## Troubleshooting

| Symptom | Fix |
|---|---|
| `INVALID STAMP`: signature does not match the tree | Code changed after signing, or the PR head is a different commit. Re-run the skill and sign again, then commit and push. |
| `MISSING STAMP` on the head commit | The trailer is not on the last commit. Check `bash scripts/skill-check/install.sh` was run, then sign again and commit. |
| Master moved, PR was updated by merging/rebasing | The tree changed. Sync with `upstream/master`, re-run the skill, sign again, commit, push. |
| `sign.sh`: signer run did not appear / failed | Check `gh auth status`, write access to the signer repo, and that the run was not waiting for environment approval. |
| `SKILL_CHECK_PUBLIC_KEY is not set` | Admin step 3 is missing. |
| Warning "Code changed since signing" | Expected after editing files post-signing. Sign again. |

## Testing the whole mechanism locally

`bash scripts/skill-check/test.sh` generates a throwaway key pair, mocks the signer with a fake
`gh`, and checks signing, the hooks and the verification logic extracted from the real workflow.
It needs OpenSSL 3+ (on macOS: `brew install openssl@3`; the system LibreSSL is not enough).
