#!/usr/bin/env bash
# Run gh as the GitHub App installation: export a minted installation token as
# GH_TOKEN and exec gh with the arguments unchanged. A push is the one non-gh
# command agents need, so it is delegated to gh-app-push.sh, which carries the
# guards and authenticates as the App too.
#
# Requires a GitHub App set up per the Setup reference in the /github-app skill.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/gh-app-token.sh"

# A failed mint must stop here: gh with an empty GH_TOKEN falls back to the
# user's own stored login.
export_app_token() {
  local token
  token=$(gh_app_token) || exit 1
  export GH_TOKEN="$token"
}

if [ "${1:-}" = git ]; then
  if [ "${2:-}" != push ]; then
    echo "gh-app.sh: only 'git push' is supported; run gh-app-push.sh for a push or a delete" >&2
    exit 2
  fi
  shift 2
  exec "$SCRIPT_DIR/gh-app-push.sh" "$@"
fi

export_app_token
exec gh "$@"
