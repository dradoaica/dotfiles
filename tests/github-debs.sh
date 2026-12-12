#!/bin/bash
# Test which GitHub release scripts/components/github-debs.sh installs: the newest one that is at least
# RELEASE_MIN_AGE_DAYS old, never a draft or a pre-release, and only when its asset has a SHA-256 digest that the
# download matches. github_release in lib/downloads.sh, which this goes through, also picks the nvm release. With
# stand-ins for curl (serving made-up releases), dpkg-query and sudo, which record how they were called, so nothing is
# downloaded or installed. CI runs it, and so does `make test`.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/support/lib.sh
source "$ROOT_DIR/tests/support/lib.sh"
TEST_DIR="$(mktemp -d)"
trap 'rm -rf "$TEST_DIR"' EXIT
mkdir -p "$TEST_DIR/repo/packages" "$TEST_DIR/bin" "$TEST_DIR/state"
cp -r "$ROOT_DIR/scripts" "$TEST_DIR/repo/"
echo 'owner/app app ^app_.*_amd64\.deb$' > "$TEST_DIR/repo/packages/github-debs.txt"
COMPONENT="$TEST_DIR/repo/scripts/components/github-debs.sh"
export CALLS="$TEST_DIR/calls" STATE="$TEST_DIR/state"
unset RELEASE_MIN_AGE_DAYS GITHUB_TOKEN

cat > "$TEST_DIR/bin/stand-in" << 'EOF'
#!/bin/sh
name="$(basename "$0")"
echo "$name $*" >> "$CALLS"
case "$name" in
  curl)
    out=""
    url=""
    while [ $# -gt 0 ]; do
      case "$1" in
        -o) out="$2"; shift ;;
        http*) url="$1" ;;
      esac
      shift
    done
    case "$url" in
      https://api.github.com/repos/owner/app/releases*) cat "$STATE/releases.json" ;;
      https://example.invalid/*.deb) printf '%s' "a deb" > "$out" ;;
      *) exit 22 ;;
    esac
    ;;
  dpkg-query) exit 1 ;;
esac
EOF
chmod +x "$TEST_DIR/bin/stand-in"
for name in curl dpkg-query sudo; do
  ln -s stand-in "$TEST_DIR/bin/$name"
done
export PATH="$TEST_DIR/bin:$PATH"

DIGEST="sha256:$(printf '%s' 'a deb' | sha256sum | cut -d' ' -f1)"
# release <tag> <published this many days ago> [draft|prerelease|no-digest|<digest>]: one release, as JSON
release() {
  local draft=false prerelease=false digest="$DIGEST"
  case "${3:-}" in
    draft) draft=true ;;
    prerelease) prerelease=true ;;
    no-digest) digest="" ;;
    ?*) digest="$3" ;;
  esac
  jq -n --arg tag "$1" --arg published "$(date -u -d "-$2 days" +%Y-%m-%dT%H:%M:%SZ)" --arg digest "$digest" \
    --argjson draft "$draft" --argjson prerelease "$prerelease" '
    {tag_name: $tag, draft: $draft, prerelease: $prerelease, published_at: $published,
     assets: [{name: "app_\($tag)_amd64.deb", browser_download_url: "https://example.invalid/\($tag).deb"}
              + (if $digest == "" then {} else {digest: $digest} end)]}'
}
# releases <release JSON...>: what the GitHub API lists
releases() { jq -s . <<< "$*" > "$STATE/releases.json"; }
# install: run the component's install with no calls recorded yet, keeping its output and exit status
install() {
  : > "$CALLS"
  status=0
  output="$(bash "$COMPONENT" install 2>&1)" || status=$?
}
downloaded() { grep -qF "https://example.invalid/$1.deb" "$CALLS"; }
apt_installed() { grep -qE '^sudo .*apt-get .*install -y .*package\.deb$' "$CALLS"; }

echo "== The release it picks"
releases "$(release 5 20 draft)" "$(release 4 15 prerelease)" "$(release 3 3)" "$(release 2 10)" "$(release 1 30)"
install
{ [ "$status" -eq 0 ] && downloaded 2 && apt_installed; } || fail "release 2 was not the one installed: $output"
! downloaded 3 || fail "a release only 3 days old was downloaded"
ok "the newest release at least 7 days old, skipping drafts, pre-releases and newer ones"

RELEASE_MIN_AGE_DAYS=0 install
{ [ "$status" -eq 0 ] && downloaded 3; } || fail "RELEASE_MIN_AGE_DAYS=0 did not install the newest release: $output"
ok "RELEASE_MIN_AGE_DAYS=0 installs the newest release"

releases "$(release 3 3)"
install
{ [ "$status" -ne 0 ] && ! apt_installed; } || fail "a release only 3 days old was installed: $output"
grep -qF "no release that is at least 7 days old" <<< "$output" || fail "the wait was not explained: $output"
ok "with only a newer release, nothing is installed, saying why"

echo "== The download"
releases "$(release 2 10 no-digest)"
install
{ [ "$status" -ne 0 ] && ! downloaded 2; } || fail "an asset without a digest was downloaded: $output"
ok "an asset without a SHA-256 digest is not downloaded"

releases "$(release 2 10 "sha256:$(printf '0%.0s' {1..64})")"
install
{ [ "$status" -ne 0 ] && downloaded 2 && ! apt_installed; } || fail "a download not matching its digest was installed"
ok "a download that does not match its digest is not installed"
