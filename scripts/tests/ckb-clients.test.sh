#!/usr/bin/env bash
# Isolated regression tests for CKB / light-client source resolution.
# These tests do not require private tokens and do not package Neuron.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=../lib/ckb-clients.sh
. "$ROOT_DIR/scripts/lib/ckb-clients.sh"

DEFAULT_CKB_REF="$(ckb_clients_read_version_file "$ROOT_DIR/.ckb-version")"
DEFAULT_LIGHT_REF="$(ckb_clients_read_version_file "$ROOT_DIR/.ckb-light-version")"

parse_url() {
  ckb_clients_parse_github_url "$1"
}

url_field() {
  local key="$1"
  awk -F= -v k="$key" '$1==k {print substr($0, index($0,"=")+1)}'
}

FAILS=0
PASS=0

assert_eq() {
  local label="$1" expected="$2" actual="$3"
  if [ "$expected" = "$actual" ]; then
    PASS=$((PASS + 1))
    echo "ok - $label"
  else
    FAILS=$((FAILS + 1))
    echo "not ok - $label"
    echo "  expected: $expected"
    echo "  actual:   $actual"
  fi
}

assert_ok() {
  local label="$1"
  if shift; "$@"; then
    PASS=$((PASS + 1))
    echo "ok - $label"
  else
    FAILS=$((FAILS + 1))
    echo "not ok - $label (command failed)"
  fi
}

assert_fail() {
  local label="$1"
  if shift; "$@"; then
    FAILS=$((FAILS + 1))
    echo "not ok - $label (expected failure)"
  else
    PASS=$((PASS + 1))
    echo "ok - $label"
  fi
}

# --- official names and default URL construction ---
assert_eq "linux ckb asset name" \
  "ckb_v0.209.0_x86_64-unknown-linux-gnu-portable.tar.gz" \
  "$(ckb_clients_ckb_asset_name linux "" v0.209.0)"

assert_eq "windows ckb asset name" \
  "ckb_v0.209.0_x86_64-pc-windows-msvc.zip" \
  "$(ckb_clients_ckb_asset_name win "" v0.209.0)"

assert_eq "mac x64 ckb asset name" \
  "ckb_v0.209.0_x86_64-apple-darwin-portable.zip" \
  "$(ckb_clients_ckb_asset_name mac x86_64 v0.209.0)"

assert_eq "mac arm64 ckb asset name" \
  "ckb_v0.209.0_aarch64-apple-darwin-portable.zip" \
  "$(ckb_clients_ckb_asset_name mac arm64 v0.209.0)"

assert_eq "linux light asset name" \
  "ckb-light-client_v0.5.4-x86_64-linux-portable.tar.gz" \
  "$(ckb_clients_light_asset_name linux v0.5.4)"

assert_eq "mac light asset name" \
  "ckb-light-client_v0.5.4-x86_64-darwin-portable.tar.gz" \
  "$(ckb_clients_light_asset_name mac v0.5.4)"

assert_eq "win light asset name" \
  "ckb-light-client_v0.5.4-x86_64-windows.tar.gz" \
  "$(ckb_clients_light_asset_name win v0.5.4)"

assert_eq "official public release URL" \
  "https://github.com/nervosnetwork/ckb-light-client/releases/download/v0.5.4/ckb-light-client_v0.5.4-x86_64-linux-portable.tar.gz" \
  "$(ckb_clients_github_release_url nervosnetwork/ckb-light-client v0.5.4 ckb-light-client_v0.5.4-x86_64-linux-portable.tar.gz)"

# develop is a branch, not a release tag; the constructed URL is still a tag-style download.
assert_eq "develop is treated as a release tag in release mode (not a special branch URL)" \
  "https://github.com/nervosnetwork/ckb-light-client/releases/download/develop/ckb-light-client_develop-x86_64-linux-portable.tar.gz" \
  "$(ckb_clients_github_release_url nervosnetwork/ckb-light-client develop ckb-light-client_develop-x86_64-linux-portable.tar.gz)"

assert_eq "private release download uses API asset URL, not a token query string" \
  "https://api.github.com/repos/example/private-ckb/releases/assets/12345" \
  "$(ckb_clients_github_api_asset_url example/private-ckb 12345)"

# Token must never appear in constructed URLs.
TOKEN_SAMPLE="ghp_example_not_a_real_token_value"
url="$(ckb_clients_github_release_url nervosnetwork/ckb v0.209.0 ckb_v0.209.0_x86_64-unknown-linux-gnu-portable.tar.gz)"
if ckb_clients_url_contains_token "$url" "$TOKEN_SAMPLE"; then
  FAILS=$((FAILS + 1))
  echo "not ok - public release URL must not include a token"
else
  PASS=$((PASS + 1))
  echo "ok - public release URL must not include a token"
fi
api_url="$(ckb_clients_github_api_asset_url example/private-ckb 99)"
if ckb_clients_url_contains_token "$api_url" "$TOKEN_SAMPLE"; then
  FAILS=$((FAILS + 1))
  echo "not ok - API asset URL must not include a token"
else
  PASS=$((PASS + 1))
  echo "ok - API asset URL must not include a token"
fi

assert_ok "official ckb repo" ckb_clients_is_official_repo nervosnetwork/ckb
assert_ok "official light repo" ckb_clients_is_official_repo nervosnetwork/ckb-light-client
assert_fail "example private repo is not official" ckb_clients_is_official_repo example/private-ckb
assert_fail "invalid repo rejected" ckb_clients_validate_repo "../etc/passwd"
assert_fail "invalid source rejected" ckb_clients_validate_source nightly
assert_ok "release source allowed" ckb_clients_validate_source release
assert_ok "source mode allowed" ckb_clients_validate_source source
assert_ok "artifact mode allowed" ckb_clients_validate_source artifact

# --- default resolution from version files ---
unset CKB_REPO CKB_LIGHT_REPO CKB_SOURCE CKB_LIGHT_SOURCE CKB_REF CKB_LIGHT_REF
unset CKB_ARTIFACT_RUN_ID CKB_ARTIFACT_NAME CKB_LIGHT_ARTIFACT_RUN_ID CKB_LIGHT_ARTIFACT_NAME
unset UPLOAD_PACKAGES CKB_CLIENTS_SENSITIVE CKB_CLIENTS_SHOULD_UPLOAD
ckb_clients_load_defaults "$ROOT_DIR"
ckb_clients_validate_resolved
ckb_clients_export_upload_flags
assert_eq "default ckb repo" "nervosnetwork/ckb" "$CKB_REPO"
assert_eq "default light repo" "nervosnetwork/ckb-light-client" "$CKB_LIGHT_REPO"
assert_eq "default ckb source" "release" "$CKB_SOURCE"
assert_eq "default light source" "release" "$CKB_LIGHT_SOURCE"
assert_eq "default ckb ref from .ckb-version" "$DEFAULT_CKB_REF" "$CKB_REF"
assert_eq "default light ref from .ckb-light-version" "$DEFAULT_LIGHT_REF" "$CKB_LIGHT_REF"
assert_eq "default is not sensitive" "false" "$CKB_CLIENTS_SENSITIVE"
assert_eq "default should upload" "true" "$CKB_CLIENTS_SHOULD_UPLOAD"

# --- official develop source is public, so upload remains allowed ---
unset CKB_REPO CKB_LIGHT_REPO CKB_SOURCE CKB_LIGHT_SOURCE CKB_REF CKB_LIGHT_REF
CKB_LIGHT_SOURCE=source
CKB_LIGHT_REF=develop
ckb_clients_load_defaults "$ROOT_DIR"
ckb_clients_validate_resolved
ckb_clients_export_upload_flags
assert_eq "official develop source is not sensitive" "false" "$CKB_CLIENTS_SENSITIVE"
assert_eq "official develop source may upload" "true" "$CKB_CLIENTS_SHOULD_UPLOAD"
assert_eq "light ref develop preserved" "develop" "$CKB_LIGHT_REF"
assert_eq "light source source preserved" "source" "$CKB_LIGHT_SOURCE"

# --- non-official repo disables upload even if UPLOAD_PACKAGES=true ---
unset CKB_REPO CKB_LIGHT_REPO CKB_SOURCE CKB_LIGHT_SOURCE CKB_REF CKB_LIGHT_REF
CKB_REPO="example/private-ckb"
CKB_REF="develop"
UPLOAD_PACKAGES=true
ckb_clients_load_defaults "$ROOT_DIR"
ckb_clients_validate_resolved
ckb_clients_export_upload_flags
assert_eq "private ckb repo is sensitive" "true" "$CKB_CLIENTS_SENSITIVE"
assert_eq "private ckb repo must not upload packages" "false" "$CKB_CLIENTS_SHOULD_UPLOAD"

# explicit opt-out
unset CKB_REPO CKB_LIGHT_REPO CKB_SOURCE CKB_LIGHT_SOURCE CKB_REF CKB_LIGHT_REF
UPLOAD_PACKAGES=false
ckb_clients_load_defaults "$ROOT_DIR"
ckb_clients_validate_resolved
ckb_clients_export_upload_flags
assert_eq "upload packages false honored for official repos" "false" "$CKB_CLIENTS_SHOULD_UPLOAD"

# artifact validation
unset CKB_REPO CKB_LIGHT_REPO CKB_SOURCE CKB_LIGHT_SOURCE CKB_REF CKB_LIGHT_REF
unset CKB_ARTIFACT_RUN_ID CKB_ARTIFACT_NAME
CKB_SOURCE=artifact
ckb_clients_load_defaults "$ROOT_DIR"
assert_fail "artifact mode without run id / name fails" ckb_clients_validate_resolved
CKB_ARTIFACT_RUN_ID=123
CKB_ARTIFACT_NAME=ckb-linux
assert_ok "artifact mode with run id and name passes" ckb_clients_validate_resolved

# --- comment parsing ---
parsed="$(ckb_clients_parse_package_comment '/package --light-client-source source --light-client-ref develop')"
assert_eq "comment parse light source" "source" "$(printf '%s\n' "$parsed" | awk -F= '/^CKB_LIGHT_SOURCE=/{print $2}')"
assert_eq "comment parse light ref" "develop" "$(printf '%s\n' "$parsed" | awk -F= '/^CKB_LIGHT_REF=/{print $2}')"

parsed="$(ckb_clients_parse_package_comment '/package -test light_client_ref=develop ckb_source=release')"
assert_eq "comment parse -test flag" "true" "$(printf '%s\n' "$parsed" | awk -F= '/^PACKAGE_RUN_TEST=/{print $2}')"
assert_eq "comment parse key=value light ref" "develop" "$(printf '%s\n' "$parsed" | awk -F= '/^CKB_LIGHT_REF=/{print $2}')"
assert_eq "comment parse key=value ckb source" "release" "$(printf '%s\n' "$parsed" | awk -F= '/^CKB_SOURCE=/{print $2}')"

assert_fail "unknown comment flag fails" ckb_clients_parse_package_comment '/package --unknown-flag foo'

# --- resolve script end-to-end (defaults) ---
# Use a clean environment so earlier test exports do not leak in.
run_resolve() {
  (
    cd "$ROOT_DIR"
    env -u CKB_REPO -u CKB_LIGHT_REPO -u CKB_SOURCE -u CKB_LIGHT_SOURCE \
      -u CKB_REF -u CKB_LIGHT_REF -u CKB_ARTIFACT_RUN_ID -u CKB_ARTIFACT_NAME \
      -u CKB_LIGHT_ARTIFACT_RUN_ID -u CKB_LIGHT_ARTIFACT_NAME -u CKB_ASSET_NAME \
      -u CKB_LIGHT_ASSET_NAME -u UPLOAD_PACKAGES -u PACKAGE_COMMENT_BODY \
      -u CKB_URL -u CKB_LIGHT_URL \
      -u INPUT_CKB_SOURCE -u INPUT_CKB_REPO -u INPUT_CKB_REF -u INPUT_CKB_URL \
      -u INPUT_CKB_ARTIFACT_RUN_ID -u INPUT_CKB_ARTIFACT_NAME -u INPUT_CKB_ASSET_NAME \
      -u INPUT_LIGHT_CLIENT_SOURCE -u INPUT_LIGHT_CLIENT_REPO -u INPUT_LIGHT_CLIENT_REF -u INPUT_LIGHT_CLIENT_URL \
      -u INPUT_LIGHT_CLIENT_ARTIFACT_RUN_ID -u INPUT_LIGHT_CLIENT_ARTIFACT_NAME \
      -u INPUT_LIGHT_CLIENT_ASSET_NAME -u INPUT_UPLOAD_PACKAGES \
      "$@" bash "$ROOT_DIR/scripts/resolve-ckb-client-env.sh"
  )
}

resolved="$(run_resolve 2>/tmp/ckb-clients-resolve-stderr.txt)"
assert_eq "resolve script default light ref" "$DEFAULT_LIGHT_REF" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_LIGHT_REF=/{print $2}')"
assert_eq "resolve script default upload" "true" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_CLIENTS_SHOULD_UPLOAD=/{print $2}')"
if grep -E 'ghp_|github_pat_|Bearer ' /tmp/ckb-clients-resolve-stderr.txt >/dev/null; then
  FAILS=$((FAILS + 1))
  echo "not ok - resolve script stderr leaked a token-like string"
else
  PASS=$((PASS + 1))
  echo "ok - resolve script stderr has no token-like string"
fi

# comment + input override via env
resolved="$(run_resolve PACKAGE_COMMENT_BODY='/package --light-client-source source --light-client-ref develop' 2>/tmp/ckb-clients-comment-stderr.txt)"
assert_eq "resolve script honors comment light ref" "develop" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_LIGHT_REF=/{print $2}')"
assert_eq "resolve script honors comment light source" "source" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_LIGHT_SOURCE=/{print $2}')"

# Filling only a ref (workflow_dispatch / comment) must select source, not release.
resolved="$(run_resolve INPUT_LIGHT_CLIENT_REF=develop 2>/dev/null)"
assert_eq "dispatch light ref only selects source mode" "source" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_LIGHT_SOURCE=/{print $2}')"
assert_eq "dispatch light ref only preserves develop" "develop" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_LIGHT_REF=/{print $2}')"
assert_eq "dispatch light ref only leaves ckb on release default" "release" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_SOURCE=/{print $2}')"

resolved="$(run_resolve INPUT_CKB_REF=develop 2>/dev/null)"
assert_eq "dispatch ckb ref only selects source mode" "source" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_SOURCE=/{print $2}')"
assert_eq "dispatch ckb ref only preserves develop" "develop" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_REF=/{print $2}')"

resolved="$(run_resolve INPUT_CKB_SOURCE=release INPUT_CKB_REF=v0.210.0 2>/dev/null)"
assert_eq "explicit release mode wins over filled ref" "release" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_SOURCE=/{print $2}')"
assert_eq "explicit release keeps provided tag" "v0.210.0" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_REF=/{print $2}')"

resolved="$(run_resolve INPUT_LIGHT_CLIENT_REF=develop INPUT_LIGHT_CLIENT_REPO=nervosnetwork/ckb-light-client 2>/dev/null)"
assert_eq "repo plus ref still selects source" "source" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_LIGHT_SOURCE=/{print $2}')"

# Comment with only --light-client-ref develop should also enter source.
resolved="$(run_resolve PACKAGE_COMMENT_BODY='/package --light-client-ref develop' 2>/dev/null)"
assert_eq "comment ref only selects source mode" "source" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_LIGHT_SOURCE=/{print $2}')"
assert_eq "comment ref only preserves develop" "develop" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_LIGHT_REF=/{print $2}')"

resolved="$(run_resolve INPUT_CKB_REPO='example/private-ckb' INPUT_CKB_REF='heads/dev' INPUT_CKB_SOURCE='source' 2>/tmp/ckb-clients-sensitive-stderr.txt)"
assert_eq "resolve script marks non-official repo sensitive" "true" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_CLIENTS_SENSITIVE=/{print $2}')"
assert_eq "resolve script disables upload for non-official repo" "false" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_CLIENTS_SHOULD_UPLOAD=/{print $2}')"
if grep -F 'example/private-ckb' /tmp/ckb-clients-sensitive-stderr.txt >/dev/null; then
  FAILS=$((FAILS + 1))
  echo "not ok - sensitive plan should not print the non-official repo name"
else
  PASS=$((PASS + 1))
  echo "ok - sensitive plan does not print the non-official repo name"
fi

# --- GitHub URL parsing (generic placeholders only) ---
parsed="$(parse_url 'https://github.com/example/private-ckb/releases/tag/v1.2.3-rc1')"
assert_eq "releases/tag URL mode is release" "release" "$(printf '%s\n' "$parsed" | url_field MODE)"
assert_eq "releases/tag URL repo" "example/private-ckb" "$(printf '%s\n' "$parsed" | url_field REPO)"
assert_eq "releases/tag URL ref" "v1.2.3-rc1" "$(printf '%s\n' "$parsed" | url_field REF)"

parsed="$(parse_url 'https://github.com/example/private-ckb/tree/v1.2.3-rc1')"
assert_eq "tree URL mode is source" "source" "$(printf '%s\n' "$parsed" | url_field MODE)"
assert_eq "tree URL repo" "example/private-ckb" "$(printf '%s\n' "$parsed" | url_field REPO)"
assert_eq "tree URL ref" "v1.2.3-rc1" "$(printf '%s\n' "$parsed" | url_field REF)"

parsed="$(parse_url 'https://github.com/nervosnetwork/ckb-light-client/tree/develop')"
assert_eq "official light-client develop tree mode" "source" "$(printf '%s\n' "$parsed" | url_field MODE)"
assert_eq "official light-client develop tree repo" "nervosnetwork/ckb-light-client" "$(printf '%s\n' "$parsed" | url_field REPO)"
assert_eq "official light-client develop tree ref" "develop" "$(printf '%s\n' "$parsed" | url_field REF)"

parsed="$(parse_url 'https://github.com/example/private-ckb/tree/feature%2Ffoo')"
assert_eq "percent-encoded slash in tree ref" "feature/foo" "$(printf '%s\n' "$parsed" | url_field REF)"
parsed="$(parse_url 'https://github.com/example/private-ckb/releases/tag/rc%2F1.2')"
assert_eq "percent-encoded slash in release tag" "rc/1.2" "$(printf '%s\n' "$parsed" | url_field REF)"

parsed="$(parse_url 'https://github.com/example/private-ckb/tree/develop/')"
assert_eq "trailing slash on tree URL is accepted" "develop" "$(printf '%s\n' "$parsed" | url_field REF)"

parsed="$(parse_url 'https://github.com/example/private-ckb/tree/feature/foo')"
assert_eq "unencoded slash in tree ref" "feature/foo" "$(printf '%s\n' "$parsed" | url_field REF)"
parsed="$(parse_url 'https://github.com/example/private-ckb/releases/tag/rc/1.2')"
assert_eq "unencoded slash in release tag" "rc/1.2" "$(printf '%s\n' "$parsed" | url_field REF)"

parsed="$(parse_url 'https://github.com/Ticoworld/ckb-light-client/tree/fix/shared-canonical-state-wo22')"
assert_eq "slash branch tree URL mode" "source" "$(printf '%s\n' "$parsed" | url_field MODE)"
assert_eq "slash branch tree URL repo" "Ticoworld/ckb-light-client" "$(printf '%s\n' "$parsed" | url_field REPO)"
assert_eq "slash branch tree URL ref" "fix/shared-canonical-state-wo22" "$(printf '%s\n' "$parsed" | url_field REF)"
assert_fail "userinfo in URL is rejected" parse_url 'https://user:token@github.com/example/private-ckb/tree/develop'
assert_fail "http URL is rejected" parse_url 'http://github.com/example/private-ckb/tree/develop'
assert_fail "unexpected host is rejected" parse_url 'https://evil.example/example/private-ckb/tree/develop'
assert_fail "github lookalike host is rejected" parse_url 'https://github.com.evil.example/example/private-ckb/tree/develop'
assert_fail "gist.github.com is rejected" parse_url 'https://gist.github.com/example/private-ckb/tree/develop'
assert_fail "raw.githubusercontent.com is rejected" parse_url 'https://raw.githubusercontent.com/example/private-ckb/tree/develop'
assert_fail "api.github.com input is rejected" parse_url 'https://api.github.com/repos/example/private-ckb/releases/tags/v1'
assert_fail "blob URL is rejected" parse_url 'https://github.com/example/private-ckb/blob/develop/README.md'
assert_fail "releases/download URL is rejected" parse_url 'https://github.com/example/private-ckb/releases/download/v1.2.3-rc1/asset.tar.gz'

# Parser errors must not echo a token from userinfo.
if parse_url 'https://user:supersecret@github.com/example/private-ckb/tree/develop' 2>/tmp/ckb-url-userinfo.err >/tmp/ckb-url-userinfo.out; then
  FAILS=$((FAILS + 1))
  echo "not ok - userinfo URL should fail"
else
  PASS=$((PASS + 1))
  echo "ok - userinfo URL fails closed"
fi
if grep -E 'supersecret|user:|@github.com' /tmp/ckb-url-userinfo.err /tmp/ckb-url-userinfo.out >/dev/null; then
  FAILS=$((FAILS + 1))
  echo "not ok - rejected URL stderr/stdout must not echo userinfo or token"
else
  PASS=$((PASS + 1))
  echo "ok - rejected URL output does not echo userinfo or token"
fi

# Resolve: URL selects mode independently for each client.
resolved="$(run_resolve INPUT_LIGHT_CLIENT_URL='https://github.com/nervosnetwork/ckb-light-client/tree/develop' 2>/dev/null)"
assert_eq "light tree URL selects source" "source" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_LIGHT_SOURCE=/{print $2}')"
assert_eq "light tree URL keeps develop" "develop" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_LIGHT_REF=/{print $2}')"
assert_eq "light tree URL leaves official ckb on release" "release" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_SOURCE=/{print $2}')"
assert_eq "official light tree may still upload" "true" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_CLIENTS_SHOULD_UPLOAD=/{print $2}')"

resolved="$(run_resolve INPUT_LIGHT_CLIENT_URL='https://github.com/Ticoworld/ckb-light-client/tree/fix/shared-canonical-state-wo22' 2>/dev/null)"
assert_eq "slash branch light tree URL selects source" "source" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_LIGHT_SOURCE=/{print $2}')"
assert_eq "slash branch light tree URL repo" "Ticoworld/ckb-light-client" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_LIGHT_REPO=/{print $2}')"
assert_eq "slash branch light tree URL ref" "fix/shared-canonical-state-wo22" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_LIGHT_REF=/{print $2}')"

resolved="$(run_resolve INPUT_CKB_URL='https://github.com/example/private-ckb/releases/tag/v1.2.3-rc1' 2>/tmp/ckb-url-release.err)"
assert_eq "ckb releases/tag URL selects release" "release" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_SOURCE=/{print $2}')"
assert_eq "ckb releases/tag URL ref" "v1.2.3-rc1" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_REF=/{print $2}')"
assert_eq "ckb releases/tag private repo is sensitive" "true" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_CLIENTS_SENSITIVE=/{print $2}')"
assert_eq "ckb releases/tag private repo must not upload" "false" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_CLIENTS_SHOULD_UPLOAD=/{print $2}')"

resolved="$(run_resolve INPUT_CKB_URL='https://github.com/example/private-ckb/tree/v1.2.3-rc1' INPUT_LIGHT_CLIENT_URL='https://github.com/nervosnetwork/ckb-light-client/tree/develop' 2>/dev/null)"
assert_eq "independent ckb tree URL is source" "source" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_SOURCE=/{print $2}')"
assert_eq "independent light tree URL is source" "source" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_LIGHT_SOURCE=/{print $2}')"
assert_eq "mixed official and private is sensitive" "true" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_CLIENTS_SENSITIVE=/{print $2}')"

# Compatible repo/ref alongside the same URL is allowed.
resolved="$(run_resolve INPUT_CKB_URL='https://github.com/example/private-ckb/tree/v1.2.3-rc1' INPUT_CKB_REPO='example/private-ckb' INPUT_CKB_REF='v1.2.3-rc1' INPUT_CKB_SOURCE='source' 2>/dev/null)"
assert_eq "matching repo/ref/source with URL is accepted" "source" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_SOURCE=/{print $2}')"

# Conflicts are rejected, not silently overridden.
if run_resolve INPUT_CKB_URL='https://github.com/example/private-ckb/tree/v1.2.3-rc1' INPUT_CKB_REF='develop' >/tmp/ckb-url-conflict-ref.out 2>/tmp/ckb-url-conflict-ref.err; then
  FAILS=$((FAILS + 1))
  echo "not ok - URL vs different ref should fail"
else
  PASS=$((PASS + 1))
  echo "ok - URL vs different ref is rejected"
fi
if run_resolve INPUT_CKB_URL='https://github.com/example/private-ckb/tree/v1.2.3-rc1' INPUT_CKB_SOURCE='release' >/tmp/ckb-url-conflict-mode.out 2>/tmp/ckb-url-conflict-mode.err; then
  FAILS=$((FAILS + 1))
  echo "not ok - tree URL vs release mode should fail"
else
  PASS=$((PASS + 1))
  echo "ok - tree URL vs release mode is rejected"
fi
if run_resolve INPUT_CKB_URL='https://github.com/example/private-ckb/releases/tag/v1.2.3-rc1' INPUT_CKB_REPO='example/other-ckb' >/tmp/ckb-url-conflict-repo.out 2>/tmp/ckb-url-conflict-repo.err; then
  FAILS=$((FAILS + 1))
  echo "not ok - URL vs different repo should fail"
else
  PASS=$((PASS + 1))
  echo "ok - URL vs different repo is rejected"
fi

# Comment --ckb-url uses the same parser.
parsed="$(ckb_clients_parse_package_comment '/package --ckb-url https://github.com/example/private-ckb/releases/tag/v1.2.3-rc1')"
assert_eq "comment parse ckb url" "https://github.com/example/private-ckb/releases/tag/v1.2.3-rc1" "$(printf '%s\n' "$parsed" | awk -F= '/^CKB_URL=/{print substr($0, index($0,"=")+1)}')"
resolved="$(run_resolve PACKAGE_COMMENT_BODY='/package --light-client-url https://github.com/nervosnetwork/ckb-light-client/tree/develop' 2>/dev/null)"
assert_eq "comment light tree URL selects source" "source" "$(printf '%s\n' "$resolved" | awk -F= '/^CKB_LIGHT_SOURCE=/{print $2}')"

# --- manifest ---
export CKB_SOURCE=release CKB_REPO=nervosnetwork/ckb CKB_REF=v0.209.0 CKB_RESOLVED_SHA=deadbeef
export CKB_LIGHT_SOURCE=source CKB_LIGHT_REPO=nervosnetwork/ckb-light-client CKB_LIGHT_REF=develop
export CKB_LIGHT_RESOLVED_SHA=cafebabe CKB_CLIENTS_SENSITIVE=false CKB_CLIENTS_SHOULD_UPLOAD=true
export CKB_RESOLVED_ASSET=ckb_v0.209.0_x86_64-unknown-linux-gnu-portable.tar.gz
export CKB_RESOLVED_SHA256=abc CKB_LIGHT_RESOLVED_ASSET=source-build CKB_LIGHT_RESOLVED_SHA256=def
tmp_manifest="$(mktemp)"
ckb_clients_write_manifest "$tmp_manifest"
assert_eq "manifest light ref" "develop" "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["ckb_light_client"]["ref"])' "$tmp_manifest")"
assert_eq "manifest records resolved sha" "cafebabe" "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["ckb_light_client"]["resolved_sha"])' "$tmp_manifest")"
assert_eq "manifest ckb ref" "v0.209.0" "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["ckb"]["ref"])' "$tmp_manifest")"
rm -f "$tmp_manifest"

# --- clone authentication: public forks must not send the private dep token ---
CLONE_TEST_TOKEN="ckb-client-test-token"
_orig_repo_is_public="$(declare -f ckb_clients_repo_is_public)"

setup_git_stub() {
  local dir log
  dir="$(mktemp -d)"
  log="$dir/git.log"
  cat > "$dir/git" <<'EOF'
#!/usr/bin/env bash
{
  printf 'invocation GIT_TERMINAL_PROMPT=%s\n' "${GIT_TERMINAL_PROMPT-}"
  for arg in "$@"; do
    printf 'arg:%s\n' "$arg"
  done
} >> "${GIT_STUB_LOG:?}"
cmd=""
args=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    -c|-C)
      shift
      [ "$#" -gt 0 ] && shift
      continue
      ;;
    --*)
      args+=("$1")
      shift
      continue
      ;;
    -*)
      shift
      continue
      ;;
    *)
      cmd="$1"
      shift
      args+=("$@")
      break
      ;;
  esac
done
if [ "$cmd" = "clone" ]; then
  dest="${args[$((${#args[@]} - 1))]}"
  mkdir -p "$dest"
fi
exit 0
EOF
  chmod +x "$dir/git"
  printf '%s %s' "$dir" "$log"
}

run_clone_auth_case() {
  local visibility="$1" repo="$2" ref="$3"
  local stub dest st
  stub="$(setup_git_stub)"
  CLONE_STUB_DIR="${stub%% *}"
  GIT_STUB_LOG="${stub#* }"
  export GIT_STUB_LOG
  dest="$CLONE_STUB_DIR/dest"
  if [ "$visibility" = "public" ]; then
    ckb_clients_repo_is_public() { return 0; }
  elif [ "$visibility" = "private" ]; then
    ckb_clients_repo_is_public() { return 1; }
  elif [ "$visibility" = "spy-private" ]; then
    CLONE_PROBE_CALLED=0
    ckb_clients_repo_is_public() { CLONE_PROBE_CALLED=1; return 1; }
  else
    echo "unknown visibility: $visibility" >&2
    return 2
  fi
  set +e
  PATH="$CLONE_STUB_DIR:$PATH" CKB_CLIENT_TOKEN="$CLONE_TEST_TOKEN" \
    NEURON_DEP_GITHUB_TOKEN="" \
    ckb_clients_clone_ref "$repo" "$ref" "$dest"
  st=$?
  set -e
  eval "$_orig_repo_is_public"
  return "$st"
}

git_stub_has_exact_arg() {
  grep -Fxq "arg:$1" "$GIT_STUB_LOG"
}

git_stub_has_arg_prefix() {
  grep -Fq "arg:$1" "$GIT_STUB_LOG"
}

assert_ok "official public clone strips ambient auth and skips visibility probe" \
  run_clone_auth_case spy-private nervosnetwork/ckb-light-client develop
assert_eq "official public clone does not probe visibility" "0" "${CLONE_PROBE_CALLED:-unset}"
if git_stub_has_exact_arg "credential.helper=" \
   && git_stub_has_exact_arg "http.extraheader=" \
   && git_stub_has_exact_arg "http.https://github.com/.extraheader=" \
   && grep -Fq "GIT_TERMINAL_PROMPT=0" "$GIT_STUB_LOG"; then
  PASS=$((PASS + 1))
  echo "ok - official public clone clears ambient git credentials"
else
  FAILS=$((FAILS + 1))
  echo "not ok - official public clone did not clear ambient git credentials"
fi
if git_stub_has_arg_prefix "http.extraheader=AUTHORIZATION:" \
   || git_stub_has_arg_prefix "$CLONE_TEST_TOKEN"; then
  FAILS=$((FAILS + 1))
  echo "not ok - official public clone must not send the private token"
else
  PASS=$((PASS + 1))
  echo "ok - official public clone does not send the private token"
fi
rm -rf "$CLONE_STUB_DIR"

assert_ok "public fork clone succeeds with a private token in the environment" \
  run_clone_auth_case public Ticoworld/ckb-light-client fix/shared-canonical-state-wo22
if git_stub_has_exact_arg "credential.helper=" \
   && git_stub_has_exact_arg "http.extraheader=" \
   && git_stub_has_exact_arg "http.https://github.com/.extraheader=" \
   && git_stub_has_exact_arg "https://github.com/Ticoworld/ckb-light-client.git" \
   && ! git_stub_has_arg_prefix "http.extraheader=AUTHORIZATION:" \
   && ! git_stub_has_arg_prefix "$CLONE_TEST_TOKEN"; then
  PASS=$((PASS + 1))
  echo "ok - public fork clone does not send the private token"
else
  FAILS=$((FAILS + 1))
  echo "not ok - public fork clone must not send the private token or put it in the URL"
fi
rm -rf "$CLONE_STUB_DIR"

assert_ok "private non-official clone still authenticates" \
  run_clone_auth_case private example/private-ckb v1.2.3-rc1
if git_stub_has_exact_arg "credential.helper=" \
   && git_stub_has_exact_arg "http.extraheader=" \
   && git_stub_has_exact_arg "http.https://github.com/.extraheader=" \
   && git_stub_has_exact_arg "http.extraheader=AUTHORIZATION: bearer $CLONE_TEST_TOKEN" \
   && git_stub_has_exact_arg "https://github.com/example/private-ckb.git"; then
  PASS=$((PASS + 1))
  echo "ok - private non-official clone sends the dependency token after clearing ambient auth"
else
  FAILS=$((FAILS + 1))
  echo "not ok - private non-official clone should authenticate with the dependency token only"
fi
# Do not print the stub log: it may contain the test token.
rm -rf "$CLONE_STUB_DIR"
eval "$_orig_repo_is_public"
unset CLONE_STUB_DIR GIT_STUB_LOG CLONE_PROBE_CALLED CLONE_TEST_TOKEN _orig_repo_is_public

# --- live public URL check for default assets (no download of archives) ---
if command -v curl >/dev/null 2>&1; then
  ckb_asset="$(ckb_clients_ckb_asset_name linux "" "$DEFAULT_CKB_REF")"
  light_asset="$(ckb_clients_light_asset_name linux "$DEFAULT_LIGHT_REF")"
  code_ckb="$(curl -sS -o /dev/null -w '%{http_code}' --max-redirs 0 --stderr /dev/null \
    "https://github.com/nervosnetwork/ckb/releases/download/${DEFAULT_CKB_REF}/${ckb_asset}" || true)"
  code_light="$(curl -sS -o /dev/null -w '%{http_code}' --max-redirs 0 --stderr /dev/null \
    "https://github.com/nervosnetwork/ckb-light-client/releases/download/${DEFAULT_LIGHT_REF}/${light_asset}" || true)"
  case "$code_ckb" in
    200|302) PASS=$((PASS + 1)); echo "ok - official ckb $DEFAULT_CKB_REF linux asset exists ($code_ckb)" ;;
    *) FAILS=$((FAILS + 1)); echo "not ok - official ckb $DEFAULT_CKB_REF linux asset http $code_ckb" ;;
  esac
  case "$code_light" in
    200|302) PASS=$((PASS + 1)); echo "ok - official light-client $DEFAULT_LIGHT_REF linux asset exists ($code_light)" ;;
    *) FAILS=$((FAILS + 1)); echo "not ok - official light-client $DEFAULT_LIGHT_REF linux asset http $code_light" ;;
  esac

  # A develop "release tag" should not exist.
  code_dev="$(curl -sS -o /dev/null -w '%{http_code}' --max-redirs 0 --stderr /dev/null \
    "https://github.com/nervosnetwork/ckb-light-client/releases/download/develop/ckb-light-client_develop-x86_64-linux-portable.tar.gz" || true)"
  case "$code_dev" in
    404) PASS=$((PASS + 1)); echo "ok - develop is not a light-client release tag (404)" ;;
    *) FAILS=$((FAILS + 1)); echo "not ok - expected 404 for develop release asset, got $code_dev" ;;
  esac
fi

# workflow_dispatch UI constraints: GitHub allows at most 25 inputs.
# Branch/ref/repo must be string fields, because Actions cannot populate a
# live dropdown of branches from another repository.
if command -v python3 >/dev/null 2>&1; then
  if python3 - "$ROOT_DIR/.github/workflows/package_for_test.yml" <<'PY'
import sys, yaml
data = yaml.safe_load(open(sys.argv[1]))
on = data.get(True) or data.get("on")
inputs = on["workflow_dispatch"]["inputs"]
if len(inputs) > 25:
    raise SystemExit(f"too many inputs: {len(inputs)}")
for key in ("ckb_url", "light_client_url", "ckb_ref", "light_client_ref", "ckb_repo", "light_client_repo"):
    typ = inputs[key].get("type", "string")
    if typ != "string" or "options" in inputs[key]:
        raise SystemExit(f"{key} must be a free-text field, got {inputs[key]}")
print(len(inputs), file=sys.stderr)
PY
  then
    PASS=$((PASS + 1))
    echo "ok - workflow_dispatch inputs are text fields within the 25-input limit"
  else
    FAILS=$((FAILS + 1))
    echo "not ok - workflow_dispatch input schema is invalid or exceeds GitHub limits"
  fi
fi

echo
echo "Passed: $PASS  Failed: $FAILS"
if [ "$FAILS" -ne 0 ]; then
  exit 1
fi
