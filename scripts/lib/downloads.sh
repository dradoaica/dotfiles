# shellcheck shell=bash
# Downloads from outside Ubuntu's archive: the wait of RELEASE_MIN_AGE_DAYS, the SHA-256 checks, and whether a
# source still answers. Loaded by scripts/lib.sh: source that, not this file.

# --- Releases and downloads -------------------------------------------------------------------------------------------

# github_api <path>: print the GitHub API response for a path such as repos/nvm-sh/nvm/releases/latest.
# Uses GITHUB_TOKEN when it is set, which raises the rate limit that shared CI runners can otherwise hit.
github_api() {
  local auth=()
  if [ -n "${GITHUB_TOKEN:-}" ]; then
    auth=(-H "Authorization: Bearer $GITHUB_TOKEN")
  fi
  curl -fsSL "${auth[@]}" "https://api.github.com/$1"
}

# Print the time, in seconds since 1970, that a release must have been published by to be installed
release_cutoff() {
  echo "$(($(date +%s) - RELEASE_MIN_AGE_DAYS * 86400))"
}

# github_release <owner/repo>: print, as JSON, the newest release of a repository that is at least
# RELEASE_MIN_AGE_DAYS old, leaving out drafts and pre-releases, or nothing when there is none
github_release() {
  github_api "repos/$1/releases?per_page=30" | jq -c --argjson cutoff "$(release_cutoff)" '
    [.[] | select((.draft or .prerelease) | not)
         | select((.published_at | fromdateiso8601) <= $cutoff)]
    | sort_by(.published_at) | last // empty'
}

# github_commit <owner/repo> <path>: print the ID of the newest commit that changed a file and is at least
# RELEASE_MIN_AGE_DAYS old, or nothing when there is none. For installers that are published from a branch rather
# than as releases, such as Homebrew's.
github_commit() {
  local until
  until="$(date -u -d "@$(release_cutoff)" +%Y-%m-%dT%H:%M:%SZ)"
  github_api "repos/$1/commits?path=$2&until=$until&per_page=1" | jq -r '.[0].sha // empty'
}

# download_verified <URL> <SHA-256> <file>: download a file and check it against its SHA-256; a file that does not
# match is removed
download_verified() {
  curl -fL --retry 2 "$1" -o "$3" || return 1
  echo "$2  $3" | sha256sum --check --quiet || {
    rm -f "$3"
    return 1
  }
}

# install_deb <URL> <SHA-256>: download a .deb, check it against its SHA-256 and install it with its dependencies
install_deb() {
  local dir status=0
  dir="$(mktemp -d)"
  # apt runs as _apt and must be able to read the download
  chmod 755 "$dir"
  if download_verified "$1" "$2" "$dir/package.deb"; then
    chmod 644 "$dir/package.deb"
    apt_get install -y "$dir/package.deb" || status=$?
  else
    status=1
  fi
  rm -rf "$dir"
  return "$status"
}

# --- Whether a source answers -----------------------------------------------------------------------------------------

# curl retries a rate limit (HTTP 429), a server error and a connection that fails before the server answers, waiting
# longer each time (1, 2, 4... seconds, or as long as the server asks). The Snap Store has both rate-limited the source
# checks and closed the TLS handshake when many of them run in a row. A server that stops answering fails the check
# instead of holding up the others.
CURL_RETRY=(--retry 5 --retry-all-errors --retry-max-time 120 --max-time 60)

# url_found <curl arguments...>: succeed when the server answers with a 2xx status. Not with --fail, which would make
# --retry-all-errors retry a 404 too, though that answer means the source is gone.
url_found() {
  local status
  status="$(curl -sSL "${CURL_RETRY[@]}" -o /dev/null -w '%{http_code}' "$@")" || return
  if [[ "$status" != 2?? ]]; then
    echo "The server answered with HTTP $status" >&2
    return 1
  fi
}

# url_exists <URL>: url_found, fetching only the first byte, so large files are not downloaded
url_exists() { url_found --range 0-0 "$1"; }
