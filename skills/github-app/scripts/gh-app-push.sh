#!/usr/bin/env bash
# Push the current branch, or delete one remote branch, as the GitHub App
# installation. Kept apart from gh-app.sh, which only runs gh: the refspec and
# delete guards are the one part with non-gh work to reason about.
#
# usage: gh-app-push.sh [--force | -f | --force-with-lease | -u | --set-upstream]
#        gh-app-push.sh --delete <branch>
#
# Push sends HEAD to origin as refs/heads/<branch>:refs/heads/<branch> and sets
# the upstream. -u and --set-upstream are no-ops; at most one force flag.
#
# Delete refuses, in this order:
#  - a name that is not a plain branch, after stripping an optional refs/heads/
#  - main, always
#  - local config that redirects pushes (remote.origin.pushurl or a
#    url.*.pushInsteadOf rewrite, includes followed): the default branch is read
#    from the fetch URL and would belong to another repository
#  - an unknown default branch: `ls-remote --symref origin HEAD` prints nothing
#    for an unborn HEAD
#  - the default branch itself, read from the remote rather than from the cached
#    local refs/remotes/origin/HEAD, which may be missing or stale
#  - a failed branch lookup, which says nothing about what the remote holds
#  - a namesake: git matches a delete refspec by suffix, so :refs/heads/feature
#    also matches a branch named refs/heads/feature. Requiring the exact ref
#    makes git either delete it or refuse the ambiguity and delete nothing
#
# Not defended: a local user who controls git configuration, environment
# variables, or timing can run `git push --delete` directly.
#
# Requires a GitHub App set up per the Setup reference in the /github-app skill.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/gh-app-token.sh"

push_usage() {
  echo "usage: gh-app-push.sh [--force | -f | --force-with-lease | -u | --set-upstream]" >&2
  echo "       gh-app-push.sh --delete <branch>" >&2
}

# A failed mint must stop here: git with an empty GH_TOKEN falls back to the
# user's own stored login.
export_app_token() {
  local token
  token=$(gh_app_token) || exit 1
  export GH_TOKEN="$token"
}

# Only flags are accepted, plus the branch named by --delete: a refspec argument
# could name main and bypass the guard. -u and --set-upstream are no-ops because
# the push below always sets the upstream. At most one force flag is accepted:
# git applies --force even when --force-with-lease is also given, so holding one
# of them would make the pair a lease check that refuses the push. --delete is
# tracked apart from its argument, so an empty name cannot read as "no delete
# requested" and fall through to a push.
delete_requested=0
delete_branch=
force_flag=
while [ "$#" -gt 0 ]; do
  case "$1" in
    --force|-f|--force-with-lease)
      [ -z "$force_flag" ] || {
        echo "gh-app-push.sh: at most one force flag: $force_flag and $1" >&2
        push_usage
        exit 2
      }
      force_flag="$1"
      shift
      ;;
    -u|--set-upstream)
      shift
      ;;
    --delete|-d)
      [ "$#" -ge 2 ] || { echo "gh-app-push.sh: --delete needs a branch name" >&2; push_usage; exit 2; }
      [ "$delete_requested" = 0 ] || { echo "gh-app-push.sh: --delete given twice" >&2; push_usage; exit 2; }
      delete_requested=1
      delete_branch="$2"
      shift 2
      ;;
    *)
      echo "gh-app-push.sh: unsupported argument: $1" >&2
      push_usage
      exit 2
      ;;
  esac
done

# A force flag alongside --delete would be ignored, so the pair is refused.
if [ "$delete_requested" = 1 ] && [ -n "$force_flag" ]; then
  echo "gh-app-push.sh: $force_flag cannot be combined with --delete" >&2
  push_usage
  exit 2
fi

repo_root="$(git rev-parse --show-toplevel)"

if [ "$delete_requested" = 1 ]; then
  # Deleting a remote branch takes no refspec, so the branch name is the whole
  # target: reject anything that is not a plain branch name (which also rejects
  # the empty name), then refuse main and the default branch.
  delete_branch="${delete_branch#refs/heads/}"
  git check-ref-format --branch "$delete_branch" >/dev/null 2>&1 || {
    echo "gh-app-push.sh: unsupported branch name to delete: $delete_branch" >&2
    exit 2
  }
  # main is refused on its own: the remote default below may well be another
  # branch, and only main is protected whatever the remote reports.
  if [ "$delete_branch" = main ]; then
    echo "gh-app-push.sh: refusing to delete main; it is always protected" >&2
    exit 2
  fi
  # The default branch is read from the fetch URL, but the push can go elsewhere:
  # remote.origin.pushurl and url.*.pushInsteadOf both redirect it. A guard that
  # cannot name the repository it is guarding does not hold, so fail closed.
  # Only local config counts: every git command here ignores global and system.
  # Includes are followed because the push follows them too.
  config_status=0
  push_redirect="$(git -C "$repo_root" config --local --includes --get-regexp \
    '^(remote\.origin\.pushurl|url\..*\.pushinsteadof)$')" || config_status=$?
  # git config exits 1 when nothing matches; anything else is a failed read,
  # where the absence of a redirect has not been established.
  if [ "$config_status" -gt 1 ]; then
    echo "gh-app-push.sh: cannot read local git config; refusing to delete $delete_branch" >&2
    exit 2
  fi
  if [ -n "$push_redirect" ]; then
    echo "gh-app-push.sh: origin redirects pushes away from its fetch URL, where the default branch cannot be verified; refusing to delete $delete_branch" >&2
    exit 2
  fi
  export_app_token
  # refs/remotes/origin/HEAD is a cached guess: a clone may lack it, and a
  # renamed or differently-configured default leaves it stale, so ask the remote
  # itself. An unborn remote HEAD prints nothing, which fails closed below.
  default_branch="$(GIT_CONFIG_GLOBAL=/dev/null \
    GIT_CONFIG_NOSYSTEM=1 \
    git -C "$repo_root" \
      -c credential.helper= \
      -c 'credential.https://github.com.helper=!gh auth git-credential' \
      -c credential.https://github.com.username=x-access-token \
      ls-remote --symref origin HEAD |
      awk '$1 == "ref:" && $3 == "HEAD" { sub("refs/heads/", "", $2); print $2 }')" \
    || default_branch=
  if [ -z "$default_branch" ]; then
    echo "gh-app-push.sh: cannot determine the default branch of origin; refusing to delete $delete_branch" >&2
    exit 2
  fi
  if [ "$delete_branch" = "$default_branch" ]; then
    echo "gh-app-push.sh: refusing to delete $delete_branch; it is the default branch" >&2
    exit 2
  fi
  # Git matches a delete refspec as a pattern by suffix: ":refs/heads/feature"
  # also matches a branch named refs/heads/feature. With the exact branch
  # present git refuses a second match as ambiguous and deletes nothing, so
  # requiring it here is what confines the deletion to the intended ref.
  remote_refs="$(GIT_CONFIG_GLOBAL=/dev/null \
    GIT_CONFIG_NOSYSTEM=1 \
    git -C "$repo_root" \
      -c credential.helper= \
      -c 'credential.https://github.com.helper=!gh auth git-credential' \
      -c credential.https://github.com.username=x-access-token \
      ls-remote --heads origin "refs/heads/${delete_branch}")" || {
    # A failed lookup says nothing about what the remote holds, so it is not
    # the "no such branch" refusal below; git's own error stays visible.
    echo "gh-app-push.sh: cannot look up branch $delete_branch on origin; refusing to delete it" >&2
    exit 2
  }
  printf '%s\n' "$remote_refs" |
    awk -v ref="refs/heads/${delete_branch}" '$2 == ref { found = 1 } END { exit !found }' || {
    echo "gh-app-push.sh: origin has no branch $delete_branch; refusing to delete a ref that only suffix-matches it" >&2
    exit 2
  }
  GIT_CONFIG_GLOBAL=/dev/null \
  GIT_CONFIG_NOSYSTEM=1 \
  exec git -C "$repo_root" \
    -c credential.helper= \
    -c 'credential.https://github.com.helper=!gh auth git-credential' \
    -c credential.https://github.com.username=x-access-token \
    push origin ":refs/heads/${delete_branch}"
fi

branch="$(git -C "$repo_root" symbolic-ref --quiet --short HEAD)" || {
  echo "gh-app-push.sh: HEAD is detached; check out a branch first" >&2
  exit 2
}
if [ "$branch" = main ]; then
  echo "gh-app-push.sh: refusing to push main; check out a working branch first" >&2
  exit 2
fi

export_app_token
# Global and system config are ignored, and `credential.helper=` empties the
# helper list, so no user credential helper can answer before the App's.
# The refspec names its destination so a local remote.origin.push mapping
# cannot redirect the branch onto main.
GIT_CONFIG_GLOBAL=/dev/null \
GIT_CONFIG_NOSYSTEM=1 \
exec git -C "$repo_root" \
  -c credential.helper= \
  -c 'credential.https://github.com.helper=!gh auth git-credential' \
  -c credential.https://github.com.username=x-access-token \
  push --set-upstream ${force_flag:+"$force_flag"} origin "refs/heads/${branch}:refs/heads/${branch}"
