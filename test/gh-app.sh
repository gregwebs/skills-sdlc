#!/usr/bin/env bash
# Functional test for skills/github-app/scripts/gh-app.sh and the token cache in
# gh-app-token.sh. gh is a PATH stub and the mint's HTTP call (gh_app_curl) is
# replaced at the function level, so no network or App credentials are needed.
set -euo pipefail

REPOSITORY_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

fail() {
  echo "gh-app test: $*" >&2
  exit 1
}

if [ -d /private/tmp ]; then
  TEMP_ROOT=/private/tmp
else
  TEMP_ROOT=/tmp
fi
WORK=$(mktemp -d "$TEMP_ROOT/skills-sdlc-gh-app.XXXXXX")
trap 'rm -rf "$WORK"' EXIT

# The real wrapper, the push script it delegates to, and the token script; a
# later gh_app_curl definition replaces only the HTTP call of the mint.
SCRIPTS="$WORK/scripts"
mkdir -p "$SCRIPTS"
cp "$REPOSITORY_ROOT/skills/github-app/scripts/gh-app.sh" \
  "$REPOSITORY_ROOT/skills/github-app/scripts/gh-app-push.sh" \
  "$REPOSITORY_ROOT/skills/github-app/scripts/gh-app-token.sh" "$SCRIPTS/"
cat >>"$SCRIPTS/gh-app-token.sh" <<'EOF'
gh_app_curl() {
  printf 'mint\n' >>"$MINT_LOG"
  [ "$MINT_STATUS" = 0 ] || return "$MINT_STATUS"
  printf '%s' "$MINT_BODY"
}
EOF
WRAPPER="$SCRIPTS/gh-app.sh"
PUSH="$SCRIPTS/gh-app-push.sh"

mkdir -p "$WORK/bin"
cat >"$WORK/bin/gh" <<'EOF'
#!/usr/bin/env bash
# Test double for gh: records argv (one per line, then an end marker) and GH_TOKEN.
printf '%s\n' "$@" '--end--' >>"$GH_ARGS_LOG"
printf '%s\n' "${GH_TOKEN:-}" >>"$GH_TOKEN_LOG"
exit "$GH_STATUS"
EOF
chmod +x "$WORK/bin/gh"

SECRETS="$WORK/secrets"
mkdir -p "$SECRETS"
printf 'Iv1.fixture' >"$SECRETS/client-id"
printf '123\n' >"$SECRETS/installation-id"
openssl genrsa -out "$SECRETS/private-key.pem" 2048 2>/dev/null \
  || fail "openssl could not generate a fixture key"

export PATH="$WORK/bin:$PATH"
export HOME="$WORK/home" XDG_CACHE_HOME="$WORK/cache" GITHUB_APP_SECRETS_DIR="$SECRETS"
export MINT_LOG="$WORK/mint.log" GH_ARGS_LOG="$WORK/gh-args.log" GH_TOKEN_LOG="$WORK/gh-token.log"
export GIT_LOG="$WORK/git-args.log" GIT_TOKEN_LOG="$WORK/git-token.log" GIT_ENV_LOG="$WORK/git-env.log"
export GIT_LS_LOG="$WORK/git-ls-remote-args.log" GIT_LS_ENV_LOG="$WORK/git-ls-remote-env.log"
export MINT_STATUS=0 GH_STATUS=0
MINTED_BODY='{"token":"minted-token","expires_at":"2099-01-01T00:00:00Z"}'
export MINT_BODY="$MINTED_BODY"
unset GH_TOKEN GITHUB_TOKEN
CACHE_FILE="$XDG_CACHE_HOME/gh-app/token.123"
MINTED_EXPIRY=4070908800 # 2099-01-01T00:00:00Z

run_tool() {
  local tool="$1"
  shift
  : >"$MINT_LOG"
  : >"$GH_ARGS_LOG"
  : >"$GH_TOKEN_LOG"
  : >"$GIT_LOG"
  : >"$GIT_TOKEN_LOG"
  : >"$GIT_ENV_LOG"
  : >"$GIT_LS_LOG"
  : >"$GIT_LS_ENV_LOG"
  last_status=0
  "$tool" "$@" >"$WORK/out" 2>"$WORK/err" || last_status=$?
  if grep -Fq -e minted-token -e cached-token "$WORK/out" "$WORK/err"; then
    fail "token leaked to command output"
  fi
}

run_wrapper() {
  run_tool "$WRAPPER" "$@"
}

# The push script is the interface of its own; most cases below go through
# gh-app.sh, which only delegates, so one set exercises it directly.
run_push() {
  run_tool "$PUSH" "$@"
}

expect_status() {
  [ "$last_status" = "$1" ] || fail "expected exit $1, got $last_status: $(cat "$WORK/err")"
}

expect_mints() {
  [ "$(wc -l <"$MINT_LOG" | tr -d ' ')" = "$1" ] || fail "expected $1 mint(s), got $(wc -l <"$MINT_LOG")"
}

expect_gh_token() {
  [ "$(cat "$GH_TOKEN_LOG")" = "$1" ] || fail "expected gh to get token $1, got: $(cat "$GH_TOKEN_LOG")"
}

expect_gh_not_run() {
  [ ! -s "$GH_ARGS_LOG" ] || fail "gh ran: $(cat "$GH_ARGS_LOG")"
}

seed_cache() {
  mkdir -p "$(dirname "$CACHE_FILE")"
  printf '%s' "$1" >"$CACHE_FILE"
}

has_mode() {
  [ -n "$(find "$1" -prune -perm "$2")" ]
}

expect_secrets_error() {
  local secrets_dir="$1" named="$2" label="$3"
  rm -rf "$XDG_CACHE_HOME"
  GITHUB_APP_SECRETS_DIR="$secrets_dir" run_wrapper api user
  [ "$last_status" != 0 ] || fail "$label exited 0"
  expect_gh_not_run
  expect_mints 0
  grep -Fq 'gh-app-token: failed to obtain installation access token' "$WORK/err" \
    || fail "$label lacked the documented diagnostic: $(cat "$WORK/err")"
  grep -Fq "missing or unusable $named" "$WORK/err" \
    || fail "$label did not name $named: $(cat "$WORK/err")"
  # A raw `cat:` or `openssl:` line would leave the user without a next step.
  ! grep -Eq '^(cat|openssl):|^Could not open' "$WORK/err" \
    || fail "$label leaked a raw tool error: $(cat "$WORK/err")"
  [ ! -e "$XDG_CACHE_HOME" ] || fail "$label wrote a cache"
}

now=$(date +%s)

# A fresh cached token is used without minting.
seed_cache "$((now + 3600))"$'\tcached-token\n'
run_wrapper api user
expect_status 0
expect_mints 0
expect_gh_token cached-token

# No cache: mint once, cache GitHub's expiry, reuse on the next call.
rm -rf "$XDG_CACHE_HOME"
run_wrapper api user
expect_status 0
expect_mints 1
expect_gh_token minted-token
[ "$(cat "$CACHE_FILE")" = "$MINTED_EXPIRY"$'\t'minted-token ] \
  || fail "unexpected cache content: $(cat "$CACHE_FILE")"
has_mode "$CACHE_FILE" 600 || fail "cache file is not mode 600"
has_mode "$(dirname "$CACHE_FILE")" 700 || fail "cache directory is not mode 700"
[ -z "$(find "$(dirname "$CACHE_FILE")" -name '.token.*')" ] || fail "temporary cache file left behind"
run_wrapper api user
expect_mints 0
expect_gh_token minted-token

# Expired, or inside the refresh margin: re-mint.
for expiry in "$((now - 10))" "$((now + 100))"; do
  seed_cache "$expiry"$'\tcached-token\n'
  run_wrapper api user
  expect_status 0
  expect_mints 1
  expect_gh_token minted-token
done

# Corrupt caches fall through to a fresh mint and never run cache content.
# The leading-zero cases must not reach $(( )), where bash would read them as
# octal and abort the call. Expiries past 12 digits are rejected too: bash
# wraps them, and `99999999999999999999 - 300` stays in the future, so an
# unbounded regex would serve that stale token until the cache was deleted.
for corrupt in \
  '' \
  'garbage' \
  $'garbage\tcached-token\n' \
  $'09\tcached-token\n' \
  $'0999999999\tcached-token\n' \
  $'9999999999999\tcached-token\n' \
  $'99999999999999999999\tcached-token\n' \
  "$((now + 3600))"$'\t\n' \
  "$((now + 3600))"$'\n' \
  "$((now + 3600))"$'\tcached-token\textra\n' \
  "$((now + 3600))"$'\tcached-token\r\n' \
  "x[\$(touch $WORK/pwned)]"$'\tcached-token\n'; do
  seed_cache "$corrupt"
  run_wrapper api user
  expect_status 0
  expect_mints 1
  expect_gh_token minted-token
done
[ ! -e "$WORK/pwned" ] || fail "cache content was evaluated"

# A directory where the cache file belongs must not swallow token temp files.
rm -rf "$XDG_CACHE_HOME"
mkdir -p "$CACHE_FILE"
run_wrapper api user
expect_status 0
expect_mints 1
expect_gh_token minted-token
[ -z "$(find "$(dirname "$CACHE_FILE")" -name '.token.*')" ] || fail "temporary cache file left behind"
rm -rf "$XDG_CACHE_HOME"

# An existing cache directory with a loose mode is tightened: the token must
# not sit in a directory another user can list.
mkdir -p "$(dirname "$CACHE_FILE")"
chmod 755 "$(dirname "$CACHE_FILE")"
run_wrapper api user
expect_status 0
has_mode "$(dirname "$CACHE_FILE")" 700 \
  || fail "a pre-existing cache directory was not tightened to mode 700"
rm -rf "$XDG_CACHE_HOME"

# With neither HOME nor XDG_CACHE_HOME there is no cache location: mint without
# caching, and leave the working directory alone. A relative XDG_CACHE_HOME or
# HOME is treated the same way, so a live token never lands in the working tree.
for shape in unset xdg-relative home-relative; do
  rm -rf "$WORK/cwd"
  mkdir -p "$WORK/cwd"
  chmod 755 "$WORK/cwd"
  : >"$MINT_LOG"
  : >"$GH_ARGS_LOG"
  : >"$GH_TOKEN_LOG"
  last_status=0
  case "$shape" in
    unset)
      (cd "$WORK/cwd" && env -u HOME -u XDG_CACHE_HOME "$WRAPPER" api user \
        >"$WORK/out" 2>"$WORK/err") || last_status=$?
      ;;
    xdg-relative)
      (cd "$WORK/cwd" && env XDG_CACHE_HOME=. "$WRAPPER" api user \
        >"$WORK/out" 2>"$WORK/err") || last_status=$?
      ;;
    home-relative)
      (cd "$WORK/cwd" && env -u XDG_CACHE_HOME HOME=. "$WRAPPER" api user \
        >"$WORK/out" 2>"$WORK/err") || last_status=$?
      ;;
  esac
  expect_status 0
  expect_mints 1
  expect_gh_token minted-token
  has_mode "$WORK/cwd" 755 || fail "$shape: the working directory's mode was changed"
  [ -z "$(ls -A "$WORK/cwd")" ] \
    || fail "$shape: files written into the working directory: $(ls -A "$WORK/cwd")"
done

# No secrets location either: a diagnostic, not an unbound-variable abort.
: >"$GH_ARGS_LOG"
last_status=0
(cd "$WORK/cwd" && env -u HOME -u XDG_CACHE_HOME -u GITHUB_APP_SECRETS_DIR "$WRAPPER" api user \
  >"$WORK/out" 2>"$WORK/err") || last_status=$?
[ "$last_status" != 0 ] || fail "missing secrets location exited 0"
expect_gh_not_run
grep -Fq 'neither GITHUB_APP_SECRETS_DIR nor HOME is set' "$WORK/err" \
  || fail "missing secrets location lacked diagnostic: $(cat "$WORK/err")"

# Without XDG_CACHE_HOME the cache lives under ~/.cache.
: >"$MINT_LOG"
env -u XDG_CACHE_HOME "$WRAPPER" api user >/dev/null 2>&1 || fail "wrapper failed without XDG_CACHE_HOME"
[ -f "$HOME/.cache/gh-app/token.123" ] || fail "default cache path not used"

# An expiry jq cannot parse still yields the token; it is just not cached.
rm -rf "$XDG_CACHE_HOME"
MINT_BODY='{"token":"minted-token","expires_at":"2099-01-01T00:00:00.000Z"}'
run_wrapper api user
MINT_BODY="$MINTED_BODY"
expect_status 0
expect_mints 1
expect_gh_token minted-token
[ ! -e "$CACHE_FILE" ] || fail "token with an unparsed expiry was cached"

# An unwritable cache location costs a mint, never the call.
printf 'not a directory' >"$WORK/not-a-dir"
XDG_CACHE_HOME="$WORK/not-a-dir" run_wrapper api user
expect_status 0
expect_mints 1
expect_gh_token minted-token

# A failed mint never runs gh, which would otherwise act as the user's own login.
rm -rf "$XDG_CACHE_HOME"
MINT_STATUS=22
run_wrapper api user
MINT_STATUS=0
[ "$last_status" != 0 ] || fail "failed mint exited 0"
expect_gh_not_run
grep -Fq 'failed to obtain installation access token' "$WORK/err" || fail "mint failure lacked diagnostic"

MINT_BODY='{"expires_at":"2099-01-01T00:00:00Z"}'
run_wrapper api user
MINT_BODY="$MINTED_BODY"
[ "$last_status" != 0 ] || fail "mint without a token exited 0"
expect_gh_not_run

GITHUB_APP_SECRETS_DIR="$WORK/absent" run_wrapper api user
[ "$last_status" != 0 ] || fail "missing secrets exited 0"
expect_gh_not_run

# Any Setup file the mint needs can be missing. Each case must fail with the
# documented diagnostic naming the file, not a raw `cat:`/`openssl:` error, and
# must never run gh, which would act as the user's own login instead.
for missing in installation-id client-id private-key.pem; do
  partial_secrets="$WORK/secrets-without-${missing%%.pem}"
  rm -rf "$partial_secrets"
  mkdir -p "$partial_secrets"
  for file in client-id installation-id private-key.pem; do
    [ "$file" = "$missing" ] || cp "$SECRETS/$file" "$partial_secrets/"
  done
  expect_secrets_error "$partial_secrets" "$partial_secrets/$missing" "missing $missing"
done
expect_secrets_error "$WORK/absent/secrets" "$WORK/absent/secrets/installation-id" \
  "missing secrets directory"

# A non-numeric installation-id is refused before the mint, the gh call, and any
# cache write: its contents are a path component of the cache file name, so
# `12/../../escape` would otherwise write the token outside the cache directory.
for installation_id in 'abc' '12/../../escape' '7 7'; do
  bad_secrets="$WORK/secrets-${installation_id//[^a-z]/}"
  rm -rf "$bad_secrets"
  mkdir -p "$bad_secrets"
  cp "$SECRETS/client-id" "$SECRETS/private-key.pem" "$bad_secrets/"
  printf '%s' "$installation_id" >"$bad_secrets/installation-id"
  rm -rf "$XDG_CACHE_HOME"
  : >"$MINT_LOG"
  : >"$GH_ARGS_LOG"
  last_status=0
  GITHUB_APP_SECRETS_DIR="$bad_secrets" "$WRAPPER" api user >"$WORK/out" 2>"$WORK/err" \
    || last_status=$?
  [ "$last_status" != 0 ] || fail "installation-id '$installation_id' was accepted"
  expect_gh_not_run
  expect_mints 0
  grep -Fq 'installation-id must be numeric' "$WORK/err" \
    || fail "installation-id '$installation_id' lacked diagnostic: $(cat "$WORK/err")"
  [ ! -e "$XDG_CACHE_HOME" ] \
    || fail "installation-id '$installation_id' wrote a cache: $(find "$XDG_CACHE_HOME" -type f)"
done

# Arguments reach gh verbatim, and gh's exit status is the wrapper's.
run_wrapper issue create --title 'a  b' --body-file 'x y.md' '' '--flag=$HOME'
expect_status 0
[ "$(cat "$GH_ARGS_LOG")" = "$(printf '%s\n' issue create --title 'a  b' --body-file 'x y.md' '' '--flag=$HOME' --end--)" ] \
  || fail "arguments changed on the way to gh: $(cat "$GH_ARGS_LOG")"
run_wrapper --help
[ "$(cat "$GH_ARGS_LOG")" = "$(printf '%s\n' --help --end--)" ] || fail "--help did not reach gh"
GH_STATUS=7
run_wrapper pr view 1
GH_STATUS=0
expect_status 7

# git push: refuses main, detached HEAD, refspecs and other git commands before
# minting; pushes the current branch with upstream otherwise.
# git is a PATH stub too: it records what the push invocation saw, then runs the
# real git, so the stub remote below stays a real push.
REAL_GIT="$(command -v git)"
export REAL_GIT
cat >"$WORK/bin/git" <<'EOF'
#!/usr/bin/env bash
# Test double for git: records a push's argv and environment, then runs real git.
for arg in "$@"; do
  if [ "$arg" = push ]; then
    printf '%s\n' "$@" '--end--' >>"$GIT_LOG"
    printf '%s\n' "${GH_TOKEN:-unset}" >>"$GIT_TOKEN_LOG"
    printf '%s\n' "${GIT_CONFIG_GLOBAL:-unset}|${GIT_CONFIG_NOSYSTEM:-unset}" >>"$GIT_ENV_LOG"
    break
  fi
  if [ "$arg" = ls-remote ]; then
    printf '%s\n' "$@" '--end--' >>"$GIT_LS_LOG"
    printf '%s\n' "${GH_TOKEN:-unset}|${GIT_CONFIG_GLOBAL:-unset}|${GIT_CONFIG_NOSYSTEM:-unset}" >>"$GIT_LS_ENV_LOG"
  fi
done
exec "$REAL_GIT" "$@"
EOF
chmod +x "$WORK/bin/git"
export RECORDING_GIT="$WORK/bin/git"

REPO="$WORK/repo" ORIGIN="$WORK/origin.git"
git init -q --bare "$ORIGIN"
git init -q "$REPO"
git -C "$REPO" symbolic-ref HEAD refs/heads/main
git -C "$REPO" -c user.name=test -c user.email=test@example.com commit -q --allow-empty -m init
git -C "$REPO" remote add origin "$ORIGIN"


for args in 'git push' 'git push --force' 'git push --force-with-lease'; do
  # shellcheck disable=SC2086 # split the case into words on purpose
  (cd "$REPO" && run_wrapper $args && expect_status 2 && expect_mints 0) || exit 1
  grep -Fq 'refusing to push main' "$WORK/err" || fail "$args on main lacked diagnostic"
done
git -C "$ORIGIN" rev-parse -q --verify refs/heads/main >/dev/null && fail "main reached origin"

git -C "$REPO" switch -q -c feature
for args in 'git push origin HEAD:main' 'git push --tags' 'git status' 'git'; do
  # shellcheck disable=SC2086 # split the case into words on purpose
  (cd "$REPO" && run_wrapper $args && expect_status 2 && expect_mints 0) || exit 1
done
git -C "$ORIGIN" rev-parse -q --verify refs/heads/main >/dev/null && fail "refspec bypassed the main guard"

# Global git config is ignored: a global pre-push hook must not run.
mkdir -p "$HOME/hooks"
printf '#!/bin/sh\ntouch "%s"\n' "$WORK/global-hook-ran" >"$HOME/hooks/pre-push"
chmod +x "$HOME/hooks/pre-push"
git config --file "$HOME/.gitconfig" core.hooksPath "$HOME/hooks"
# A local push refspec cannot redirect the branch onto main.
git -C "$REPO" config remote.origin.push refs/heads/feature:refs/heads/main
(cd "$REPO" && run_wrapper git push && expect_status 0) || exit 1
git -C "$ORIGIN" rev-parse -q --verify refs/heads/feature >/dev/null || fail "feature was not pushed"
[ "$(cat "$GIT_TOKEN_LOG")" = minted-token ] \
  || fail "push did not carry the App token: $(cat "$GIT_TOKEN_LOG")"
[ "$(cat "$GIT_ENV_LOG")" = '/dev/null|1' ] \
  || fail "push did not isolate git config: $(cat "$GIT_ENV_LOG")"
[ "$(cat "$GIT_LOG")" = "$(printf '%s\n' -C "$REPO" \
  -c credential.helper= \
  -c 'credential.https://github.com.helper=!gh auth git-credential' \
  -c credential.https://github.com.username=x-access-token \
  push --set-upstream origin "refs/heads/feature:refs/heads/feature" --end--)" ] \
  || fail "unexpected git push invocation:"$'\n'"$(cat "$GIT_LOG")"
[ "$(git -C "$REPO" rev-parse --abbrev-ref 'feature@{upstream}')" = origin/feature ] || fail "upstream not set"
[ ! -e "$WORK/global-hook-ran" ] || fail "global git config was used"
git -C "$ORIGIN" rev-parse -q --verify refs/heads/main >/dev/null && fail "remote.origin.push mapped the branch onto main"
git -C "$REPO" config --unset remote.origin.push

git -C "$REPO" -c user.name=test -c user.email=test@example.com commit -q --allow-empty --amend -m rewritten
(cd "$REPO" && run_wrapper git push --force-with-lease && expect_status 0) || exit 1
[ "$(git -C "$ORIGIN" rev-parse refs/heads/feature)" = "$(git -C "$REPO" rev-parse HEAD)" ] \
  || fail "--force-with-lease did not update origin"
grep -Fq -- '--force-with-lease' "$GIT_LOG" || fail "--force-with-lease did not reach git"

# -u and --set-upstream are accepted as no-ops: the push always sets the
# upstream, so they must not reach git and change the invocation.
for flag in -u --set-upstream; do
  (cd "$REPO" && run_wrapper git push "$flag" && expect_status 0) || exit 1
  [ "$(cat "$GIT_LOG")" = "$(printf '%s\n' -C "$REPO" \
    -c credential.helper= \
    -c 'credential.https://github.com.helper=!gh auth git-credential' \
    -c credential.https://github.com.username=x-access-token \
    push --set-upstream origin "refs/heads/feature:refs/heads/feature" --end--)" ] \
    || fail "git push $flag changed the invocation:"$'\n'"$(cat "$GIT_LOG")"
done

# --force and -f are forwarded to git rather than dropped. Each amend gets its
# own message and the same fixed committer date, so its hash differs from the
# pre-amend one even within the same second; an unchanged hash would let an
# already-up-to-date push pass for the force rewrite under test.
for flag in --force -f; do
  before_amend=$(git -C "$REPO" rev-parse HEAD)
  GIT_COMMITTER_DATE='2020-01-01T00:00:00Z' git -C "$REPO" \
    -c user.name=test -c user.email=test@example.com \
    commit -q --allow-empty --amend -m "rewritten by $flag"
  after_amend=$(git -C "$REPO" rev-parse HEAD)
  [ "$after_amend" != "$before_amend" ] \
    || fail "git push $flag fixture: the amend did not change the commit"
  (cd "$REPO" && run_wrapper git push "$flag" && expect_status 0) || exit 1
  [ "$(cat "$GIT_LOG")" = "$(printf '%s\n' -C "$REPO" \
    -c credential.helper= \
    -c 'credential.https://github.com.helper=!gh auth git-credential' \
    -c credential.https://github.com.username=x-access-token \
    push --set-upstream "$flag" origin "refs/heads/feature:refs/heads/feature" --end--)" ] \
    || fail "git push $flag did not reach git:"$'\n'"$(cat "$GIT_LOG")"
  [ "$(git -C "$ORIGIN" rev-parse refs/heads/feature)" = "$after_amend" ] \
    || fail "git push $flag did not update origin"
  [ "$(git -C "$ORIGIN" rev-parse refs/heads/feature)" != "$before_amend" ] \
    || fail "git push $flag did not rewrite origin"
done

# Two force flags are refused: keeping only the last one would turn a
# --force --force-with-lease push into a lease check that refuses it.
for args in 'git push --force --force-with-lease' 'git push -f --force-with-lease'; do
  # shellcheck disable=SC2086 # split the case into words on purpose
  (cd "$REPO" && run_wrapper $args && expect_status 2 && expect_mints 0) || exit 1
  grep -Fq 'at most one force flag' "$WORK/err" \
    || fail "$args lacked the repeated-force diagnostic: $(cat "$WORK/err")"
done
# An empty delete target must not read as "no delete": on an attached branch
# that used to fall through to a normal push and publish the branch.
before_delete=$(git -C "$ORIGIN" rev-parse refs/heads/feature)
git -C "$REPO" -c user.name=test -c user.email=test@example.com commit -q --allow-empty -m unpushed
(cd "$REPO" && run_wrapper git push --delete '' && expect_status 2 && expect_mints 0) || exit 1
grep -Fq 'unsupported branch name to delete' "$WORK/err" || fail "empty --delete lacked diagnostic"
[ "$(git -C "$ORIGIN" rev-parse refs/heads/feature)" = "$before_delete" ] \
  || fail "empty --delete pushed feature"
git -C "$REPO" reset -q --hard HEAD~1

git -C "$REPO" switch -q --detach
(cd "$REPO" && run_wrapper git push && expect_status 2 && expect_mints 0) || exit 1

# --delete removes one named remote branch, needs no checked-out branch, and
# carries the same credential and config isolation as a push. The fixture
# remote's default is set with `git symbolic-ref HEAD`, so every push stays
# local. A stale local origin/HEAD pointing elsewhere must not be consulted.
git -C "$ORIGIN" symbolic-ref HEAD refs/heads/main
git -C "$REPO" push -q "$ORIGIN" refs/heads/main:refs/heads/main refs/heads/feature:refs/heads/feature
git -C "$REPO" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/trunk
(cd "$REPO" && run_wrapper git push --delete feature && expect_status 0) || exit 1
[ "$(cat "$GIT_TOKEN_LOG")" = minted-token ] \
  || fail "delete did not carry the App token: $(cat "$GIT_TOKEN_LOG")"
[ "$(cat "$GIT_ENV_LOG")" = '/dev/null|1' ] \
  || fail "delete did not isolate git config: $(cat "$GIT_ENV_LOG")"
[ "$(cat "$GIT_LOG")" = "$(printf '%s\n' -C "$REPO" \
  -c credential.helper= \
  -c 'credential.https://github.com.helper=!gh auth git-credential' \
  -c credential.https://github.com.username=x-access-token \
  push origin :refs/heads/feature --end--)" ] \
  || fail "unexpected git delete invocation:"$'\n'"$(cat "$GIT_LOG")"
# The default branch is resolved by asking the remote, and the branch to delete
# must exist there, both with the same isolation.
[ "$(cat "$GIT_LS_LOG")" = "$(printf '%s\n' -C "$REPO" \
  -c credential.helper= \
  -c 'credential.https://github.com.helper=!gh auth git-credential' \
  -c credential.https://github.com.username=x-access-token \
  ls-remote --symref origin HEAD --end-- \
  -C "$REPO" \
  -c credential.helper= \
  -c 'credential.https://github.com.helper=!gh auth git-credential' \
  -c credential.https://github.com.username=x-access-token \
  ls-remote --heads origin refs/heads/feature --end--)" ] \
  || fail "unexpected default-branch or exact-ref lookup:"$'\n'"$(cat "$GIT_LS_LOG")"
[ "$(cat "$GIT_LS_ENV_LOG")" = "$(printf '%s\n' 'minted-token|/dev/null|1' 'minted-token|/dev/null|1')" ] \
  || fail "a lookup lacked the token or config isolation: $(cat "$GIT_LS_ENV_LOG")"
git -C "$ORIGIN" rev-parse -q --verify refs/heads/feature >/dev/null && fail "feature was not deleted"
git -C "$ORIGIN" rev-parse -q --verify refs/heads/main >/dev/null || fail "deleting feature removed main"

# A local pushurl sends the delete somewhere other than the origin whose default
# branch was read: refuse before minting, and leave both repositories alone.
PUSH_ORIGIN="$WORK/push-origin.git"
git init -q --bare "$PUSH_ORIGIN"
git -C "$PUSH_ORIGIN" symbolic-ref HEAD refs/heads/main
git -C "$REPO" push -q "$ORIGIN" refs/heads/feature:refs/heads/feature
git -C "$REPO" push -q "$PUSH_ORIGIN" refs/heads/feature:refs/heads/feature
git -C "$REPO" config remote.origin.pushurl "$PUSH_ORIGIN"
(cd "$REPO" && run_wrapper git push --delete feature && expect_status 2 && expect_mints 0) || exit 1
grep -Fq 'redirects pushes away from its fetch URL' "$WORK/err" \
  || fail "a differing pushurl lacked diagnostic: $(cat "$WORK/err")"
[ ! -s "$GIT_LOG" ] || fail "a differing pushurl still pushed: $(cat "$GIT_LOG")"
[ "$(git -C "$ORIGIN" rev-parse refs/heads/feature)" = "$(git -C "$REPO" rev-parse refs/heads/feature)" ] \
  || fail "a differing pushurl deleted from the fetch repository"
[ "$(git -C "$PUSH_ORIGIN" rev-parse refs/heads/feature)" = "$(git -C "$REPO" rev-parse refs/heads/feature)" ] \
  || fail "a differing pushurl deleted from the push repository"
git -C "$REPO" config --unset remote.origin.pushurl

# A local url.*.pushInsteadOf rewrite sends pushes to another repository just as
# a pushurl does, without naming a pushurl: refuse before minting, and leave
# both repositories' branches alone.
PUSH_INSTEAD_ORIGIN="$WORK/push-instead-of-origin.git"
git init -q --bare "$PUSH_INSTEAD_ORIGIN"
git -C "$PUSH_INSTEAD_ORIGIN" symbolic-ref HEAD refs/heads/main
git -C "$REPO" push -q "$PUSH_INSTEAD_ORIGIN" refs/heads/feature:refs/heads/feature
git -C "$REPO" config "url.$PUSH_INSTEAD_ORIGIN.pushInsteadOf" "$ORIGIN"
(cd "$REPO" && run_wrapper git push --delete feature && expect_status 2 && expect_mints 0) || exit 1
grep -Fq 'redirects pushes away from its fetch URL' "$WORK/err" \
  || fail "a pushInsteadOf rewrite lacked diagnostic: $(cat "$WORK/err")"
[ ! -s "$GIT_LOG" ] || fail "a pushInsteadOf rewrite still pushed: $(cat "$GIT_LOG")"
for repository in "$ORIGIN" "$PUSH_INSTEAD_ORIGIN"; do
  [ "$(git -C "$repository" rev-parse refs/heads/feature)" \
    = "$(git -C "$REPO" rev-parse refs/heads/feature)" ] \
    || fail "a pushInsteadOf rewrite deleted feature from $repository"
done
git -C "$REPO" config --remove-section "url.$PUSH_INSTEAD_ORIGIN"

# A config read that fails is not a config with no redirect: the wrapper cannot
# establish where the delete would land, so it refuses before minting.
CONFIG_FAIL_BIN="$WORK/config-fail-bin"
mkdir -p "$CONFIG_FAIL_BIN"
cat >"$CONFIG_FAIL_BIN/git" <<'EOF'
#!/usr/bin/env bash
# Test double: every call but config is passed to the recording double.
for arg in "$@"; do
  if [ "$arg" = config ]; then
    echo 'fatal: fixture config read failure' >&2
    exit 128
  fi
done
exec "$RECORDING_GIT" "$@"
EOF
chmod +x "$CONFIG_FAIL_BIN/git"
(cd "$REPO" && PATH="$CONFIG_FAIL_BIN:$PATH" run_wrapper git push --delete feature \
  && expect_status 2 && expect_mints 0) || exit 1
grep -Fq 'cannot read local git config' "$WORK/err" \
  || fail "a failed config read lacked diagnostic: $(cat "$WORK/err")"
[ ! -s "$GIT_LOG" ] || fail "a failed config read still pushed: $(cat "$GIT_LOG")"

# main is refused whatever the remote's default is: here it is trunk.
git -C "$ORIGIN" symbolic-ref HEAD refs/heads/trunk
git -C "$REPO" push -q "$ORIGIN" refs/heads/main:refs/heads/trunk
for spec in \
  'git push --delete main|refusing to delete main' \
  'git push --delete|--delete needs a branch name' \
  'git push --delete feature:main|unsupported branch name to delete: feature:main' \
  'git push --delete refs/heads/main|refusing to delete main' \
  'git push -d main|refusing to delete main'; do
  args=${spec%%|*}
  # shellcheck disable=SC2086 # split the case into words on purpose
  (cd "$REPO" && run_wrapper $args && expect_status 2 && expect_mints 0) || exit 1
  grep -Fq -- "${spec#*|}" "$WORK/err" || fail "$args lacked its diagnostic: $(cat "$WORK/err")"
done
git -C "$ORIGIN" rev-parse -q --verify refs/heads/main >/dev/null || fail "a refused delete removed main"
git -C "$ORIGIN" rev-parse -q --verify refs/heads/trunk >/dev/null || fail "a refused delete removed trunk"

# A force flag alongside --delete is refused rather than ignored.
(cd "$REPO" && run_wrapper git push --delete feature --force && expect_status 2 && expect_mints 0) || exit 1
grep -Fq 'cannot be combined with --delete' "$WORK/err" \
  || fail "--force with --delete lacked diagnostic: $(cat "$WORK/err")"

# The remote's default is refused even though the local origin/HEAD names
# main, and again once that local ref is gone.
git -C "$REPO" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
(cd "$REPO" && run_wrapper git push --delete trunk && expect_status 2) || exit 1
grep -Fq 'refusing to delete trunk' "$WORK/err" \
  || fail "deleting the remote default branch lacked diagnostic"
git -C "$REPO" symbolic-ref --delete refs/remotes/origin/HEAD
(cd "$REPO" && run_wrapper git push --delete trunk && expect_status 2) || exit 1
grep -Fq 'refusing to delete trunk' "$WORK/err" \
  || fail "deleting the remote default without a local origin/HEAD lacked diagnostic"
git -C "$ORIGIN" rev-parse -q --verify refs/heads/trunk >/dev/null || fail "trunk was deleted"

# An unborn remote HEAD cannot name a default branch: fail closed, delete nothing.
git -C "$REPO" push -q "$ORIGIN" refs/heads/feature:refs/heads/feature
git -C "$ORIGIN" symbolic-ref HEAD refs/heads/never-created
(cd "$REPO" && run_wrapper git push --delete feature && expect_status 2) || exit 1
grep -Fq 'cannot determine the default branch' "$WORK/err" \
  || fail "an undeterminable default branch did not fail closed: $(cat "$WORK/err")"
git -C "$ORIGIN" rev-parse -q --verify refs/heads/feature >/dev/null \
  || fail "an undeterminable default branch deleted feature"
[ ! -s "$GIT_LOG" ] || fail "an undeterminable default branch still pushed: $(cat "$GIT_LOG")"

# With a default branch again, a non-default branch deletes.
git -C "$ORIGIN" symbolic-ref HEAD refs/heads/main
(cd "$REPO" && run_wrapper git push --delete feature && expect_status 0) || exit 1
git -C "$ORIGIN" rev-parse -q --verify refs/heads/feature >/dev/null && fail "feature was not deleted"

# git matches a delete refspec by suffix, so ":refs/heads/feature" also matches
# a branch literally named refs/heads/feature. Without that branch, the wrapper
# must refuse rather than let the delete reach the nested ref.
NESTED_REPO="$WORK/nested-repo" NESTED_ORIGIN="$WORK/nested-origin.git"
git init -q --bare "$NESTED_ORIGIN"
git init -q "$NESTED_REPO"
git -C "$NESTED_REPO" symbolic-ref HEAD refs/heads/main
git -C "$NESTED_REPO" -c user.name=test -c user.email=test@example.com commit -q --allow-empty -m init
git -C "$NESTED_REPO" remote add origin "$NESTED_ORIGIN"
git -C "$NESTED_REPO" push -q "$NESTED_ORIGIN" \
  refs/heads/main:refs/heads/main refs/heads/main:refs/heads/refs/heads/feature
git -C "$NESTED_ORIGIN" symbolic-ref HEAD refs/heads/main
(cd "$NESTED_REPO" && run_wrapper git push --delete feature && expect_status 2) || exit 1
grep -Fq 'origin has no branch feature' "$WORK/err" \
  || fail "a name matching only a nested ref lacked diagnostic: $(cat "$WORK/err")"
[ ! -s "$GIT_LOG" ] || fail "a name matching only a nested ref still pushed: $(cat "$GIT_LOG")"
git -C "$NESTED_ORIGIN" rev-parse -q --verify refs/heads/refs/heads/feature >/dev/null \
  || fail "--delete feature removed the branch named refs/heads/feature"
git -C "$NESTED_ORIGIN" rev-parse -q --verify refs/heads/main >/dev/null || fail "main was deleted"

# An exact-ref lookup that fails says nothing about what the remote holds. It
# must not read as "no such branch": git's suffix-matched delete would still
# reach the remote. The double below fails only the --heads lookup and passes
# every other call to the recording double, so the earlier lookups succeed.
LOOKUP_FAIL_BIN="$WORK/lookup-fail-bin"
mkdir -p "$LOOKUP_FAIL_BIN"
cat >"$LOOKUP_FAIL_BIN/git" <<'EOF'
#!/usr/bin/env bash
# Test double: the exact-ref lookup fails, every other call is passed on.
case " $* " in
  *' ls-remote --heads '*) echo 'fatal: fixture lookup failure' >&2; exit 128 ;;
esac
exec "$RECORDING_GIT" "$@"
EOF
chmod +x "$LOOKUP_FAIL_BIN/git"
git -C "$NESTED_REPO" push -q "$NESTED_ORIGIN" refs/heads/main:refs/heads/feature
(cd "$NESTED_REPO" && PATH="$LOOKUP_FAIL_BIN:$PATH" run_wrapper git push --delete feature \
  && expect_status 2) || exit 1
grep -Fq 'cannot look up branch feature on origin' "$WORK/err" \
  || fail "a failed exact-ref lookup lacked diagnostic: $(cat "$WORK/err")"
grep -Fq 'fatal: fixture lookup failure' "$WORK/err" \
  || fail "a failed exact-ref lookup hid git's error: $(cat "$WORK/err")"
! grep -Fq 'origin has no branch feature' "$WORK/err" \
  || fail "a failed exact-ref lookup was reported as a missing branch: $(cat "$WORK/err")"
[ ! -s "$GIT_LOG" ] || fail "a failed exact-ref lookup still pushed: $(cat "$GIT_LOG")"
git -C "$NESTED_ORIGIN" rev-parse -q --verify refs/heads/feature >/dev/null \
  || fail "a failed exact-ref lookup deleted feature"

# gh-app-push.sh is usable on its own, not only through the delegation in
# gh-app.sh. It pushes the current branch with an upstream and deletes a
# branch, with the same token and config isolation.
git -C "$NESTED_REPO" switch -q -c standalone
git -C "$NESTED_REPO" push -q "$NESTED_ORIGIN" refs/heads/main:refs/heads/standalone
(cd "$NESTED_REPO" && run_push -u && expect_status 0) || exit 1
[ "$(git -C "$NESTED_ORIGIN" rev-parse refs/heads/standalone)" = "$(git -C "$NESTED_REPO" rev-parse HEAD)" ] \
  || fail "gh-app-push.sh did not push the branch"
[ "$(git -C "$NESTED_REPO" rev-parse --abbrev-ref 'standalone@{upstream}')" = origin/standalone ] \
  || fail "gh-app-push.sh did not set the upstream"
[ "$(cat "$GIT_ENV_LOG")" = '/dev/null|1' ] \
  || fail "gh-app-push.sh did not isolate git config: $(cat "$GIT_ENV_LOG")"
(cd "$NESTED_REPO" && run_push --delete standalone && expect_status 0) || exit 1
git -C "$NESTED_ORIGIN" rev-parse -q --verify refs/heads/standalone >/dev/null \
  && fail "gh-app-push.sh did not delete the branch"

# The delegation keeps its old interface and refuses every other git command.
(cd "$REPO" && run_wrapper git status && expect_status 2 && expect_mints 0) || exit 1
grep -Fq "only 'git push' is supported" "$WORK/err" || fail "git status lacked its diagnostic"

echo 'gh-app test passed'
