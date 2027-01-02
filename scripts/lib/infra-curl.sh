#!/usr/bin/env bash
# curl helpers that keep bearer tokens off argv (curl -K - from stdin).
set -euo pipefail
shopt -s inherit_errexit 2>/dev/null || true

infra_curl_k() {
  curl -fsS -K - "$@"
}

# Prints HTTP status code for a HEAD request (three digits).
# Optional second argument: user:password for HTTP basic auth (passed via curl -K -, not -u).
# Non-zero exit on connect failure.
infra_curl_head_code() {
  local url="$1"
  local basic_auth="${2:-}"
  local code
  if [ -n "$basic_auth" ]; then
    local user="${basic_auth%%:*}"
    local pass="${basic_auth#*:}"
    code="$(
      {
        printf 'user = "%s:%s"\n' "$user" "$pass"
        printf 'url = "%s"\n' "$url"
        printf 'request = "HEAD"\n'
      } | curl -sS -o /dev/null -w '%{http_code}' -K - --max-time 15 --connect-timeout 5
    )"
  else
    code="$(curl -sS -o /dev/null -w '%{http_code}' -I --max-time 15 --connect-timeout 5 "$url")"
  fi
  if ! [[ "$code" =~ ^[0-9]{3}$ ]] || [ "$code" = "000" ]; then
    return 1
  fi
  echo "$code"
}

infra_curl_get() {
  local url="$1"
  local token="$2"
  {
    printf 'header = "Authorization: Bearer %s"\n' "$token"
    printf 'url = "%s"\n' "$url"
  } | infra_curl_k
}

infra_curl_get_query() {
  local base_url="$1"
  local token="$2"
  shift 2
  local url="$base_url"
  local sep='?'
  local pair key val
  for pair in "$@"; do
    key="${pair%%=*}"
    val="${pair#*=}"
    url+="${sep}$(printf '%s=%s' "$key" "$val" | jq -sRr @uri)"
    sep='&'
  done
  infra_curl_get "$url" "$token"
}

infra_curl_post_json() {
  local url="$1"
  local token="$2"
  local json_body="$3"
  {
    printf 'header = "Authorization: Bearer %s"\n' "$token"
    printf 'header = "Content-Type: application/json"\n'
    printf 'url = "%s"\n' "$url"
    printf 'request = "POST"\n'
  } | infra_curl_k --data-binary "$json_body"
}

infra_curl_delete() {
  local url="$1"
  local token="$2"
  {
    printf 'header = "Authorization: Bearer %s"\n' "$token"
    printf 'url = "%s"\n' "$url"
    printf 'request = "DELETE"\n'
  } | infra_curl_k
}