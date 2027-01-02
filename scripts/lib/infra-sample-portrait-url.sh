#!/usr/bin/env bash
# Helpers for CASE_PORTRAIT_SAMPLE_URL validation (staging healthcheck).
set -euo pipefail

STAGING_APP_HOST="${STAGING_APP_HOST:-staging.ebwiki.org}"

# Parse URL; prints four lines: scheme, hostname, has_userinfo (true/false), path.
infra_parse_sample_portrait_url() {
  local url="$1"
  python3 - "$url" <<'PY'
import sys, urllib.parse
u = urllib.parse.urlparse(sys.argv[1])
has_userinfo = bool(u.username or u.password)
host = u.hostname or ""
print(u.scheme)
print(host)
print("true" if has_userinfo else "false")
print(u.path or "")
PY
}

# Exits 0 when URL is allowed for an unauthenticated HEAD; 1 with message on stderr when not.
infra_refuse_unsafe_sample_portrait_url() {
  local url="$1"
  local scheme host has_userinfo path
  mapfile -t parts < <(infra_parse_sample_portrait_url "$url")
  scheme="${parts[0]}"
  host="${parts[1]}"
  has_userinfo="${parts[2]}"
  path="${parts[3]}"

  if [ "$has_userinfo" = true ]; then
  echo "CASE_PORTRAIT_SAMPLE_URL must not embed credentials in the URL" >&2
    return 1
  fi
  if [[ "$host" == *".r2.cloudflarestorage.com" ]] || [[ "$host" == "r2.cloudflarestorage.com" ]]; then
    echo "CASE_PORTRAIT_SAMPLE_URL must be an app URL, not a direct R2 object URL" >&2
    return 1
  fi
  if [[ "$host" == "r2.dev" ]] || [[ "$host" == *".r2.dev" ]]; then
    echo "CASE_PORTRAIT_SAMPLE_URL must be an app URL, not an r2.dev URL" >&2
    return 1
  fi
  if [ "$scheme" != "https" ]; then
    echo "CASE_PORTRAIT_SAMPLE_URL must use https" >&2
    return 1
  fi
  if [ "$host" != "$STAGING_APP_HOST" ]; then
    echo "CASE_PORTRAIT_SAMPLE_URL host must be ${STAGING_APP_HOST}, not ${host:-<empty>}" >&2
    return 1
  fi
  if [[ "$path" == *"${STAGING_APP_HOST}"* ]]; then
    echo "CASE_PORTRAIT_SAMPLE_URL must not put the staging host in the path" >&2
    return 1
  fi
  return 0
}

# When staging basic auth env is set, returns user:pass only for https://staging.ebwiki.org.
# Otherwise prints nothing and exits 0. Fails when credentials are set but URL is not the staging app host.
infra_staging_basic_auth_for_sample() {
  local url="$1"
  local scheme host has_userinfo _path
  mapfile -t parts < <(infra_parse_sample_portrait_url "$url")
  scheme="${parts[0]}"
  host="${parts[1]}"
  has_userinfo="${parts[2]}"

  if [ -z "${STAGING_USERNAME:-}" ] || [ -z "${STAGING_PASSWORD:-}" ]; then
    return 0
  fi
  if [ "$has_userinfo" = true ]; then
    echo "CASE_PORTRAIT_SAMPLE_URL must not embed credentials; use STAGING_USERNAME and STAGING_PASSWORD" >&2
    return 1
  fi
  if [ "$scheme" != "https" ] || [ "$host" != "$STAGING_APP_HOST" ]; then
    echo "staging basic auth credentials apply only to https://${STAGING_APP_HOST}/ URLs" >&2
    return 1
  fi
  printf '%s:%s' "$STAGING_USERNAME" "$STAGING_PASSWORD"
}