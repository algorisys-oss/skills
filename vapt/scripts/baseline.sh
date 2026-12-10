#!/usr/bin/env bash
#
# baseline.sh - non-intrusive first look at an in-scope web target.
#
# Sends a small, fixed set of ordinary GET/HEAD requests (about 25 per URL),
# at or below the scope file's rate, and reports what a browser could already
# see: missing security headers, weak cookie flags, CORS that reflects a
# foreign Origin, plain-HTTP exposure, information-leaking headers, the TLS
# certificate's expiry, and well-known files that should not be public
# (.git, .env, API docs, debug endpoints). No payloads, no fuzzing, no logins.
#
# Every target is checked with scope.sh first; out-of-scope targets are skipped.
#
# Usage:
#   baseline.sh URL [URL...]
#   VAPT_SCOPE=path/to/vapt-scope.txt baseline.sh https://app.staging.example.com
#
# Output: CHECK \t HINT \t URL \t detail     (HINT = high|medium|low|info, a triage hint, not a verdict)
# Exit: 0 = ran (findings or not), 2 = scope invalid or curl missing.

set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
SCOPE_SH="$HERE/scope.sh"
UA="vapt-baseline/1.0 (authorized security test)"
PROBE_ORIGIN="https://vapt-cors-probe.invalid"

command -v curl >/dev/null 2>&1 || { echo "baseline: curl is required" >&2; exit 2; }
[ $# -gt 0 ] || { sed -n '2,22p' "$0"; exit 2; }

"$SCOPE_SH" show >/dev/null || exit 2
RATE="$("$SCOPE_SH" rate)"
# delay between requests, from the rate (req/s); awk handles fractional rates
DELAY="$(awk -v r="$RATE" 'BEGIN { if (r <= 0) r = 1; printf "%.3f", 1 / r }')"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

out() { printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4"; }

# req NAME URL [curl args...]  -> headers in $TMP/NAME.h, body (first 4 KB) in $TMP/NAME.b, status echoed
req() {
  local name="$1" url="$2"; shift 2
  sleep "$DELAY"
  curl -sS -k -o "$TMP/$name.b" -D "$TMP/$name.h" --max-time 15 --max-filesize 65536 \
       -A "$UA" -w '%{http_code}' "$@" "$url" 2>/dev/null || echo "000"
}

hdr() { grep -i "^$1:" "$TMP/$2.h" 2>/dev/null | tail -n1 | cut -d: -f2- | tr -d '\r' | sed 's/^ *//'; }

for URL in "$@"; do
  if ! "$SCOPE_SH" check "$URL" >/dev/null; then
    out "SCOPE" "info" "$URL" "out of scope - skipped, nothing sent"
    continue
  fi
  base="${URL%/}"
  origin="$(printf '%s' "$base" | sed -E 's#^(https?://[^/]+).*#\1#')"
  host="$(printf '%s' "$origin" | sed -E 's#^https?://##; s#:.*##')"

  code="$(req main "$base/")"
  if [ "$code" = "000" ]; then out "REACH" "info" "$URL" "no response (DNS, firewall or TLS failure)"; continue; fi
  out "REACH" "info" "$URL" "HTTP $code"

  # ---- security headers --------------------------------------------------
  case "$origin" in https://*)
    [ -n "$(hdr strict-transport-security main)" ] || out "HDR-HSTS-MISSING" "medium" "$URL" "no Strict-Transport-Security";;
  esac
  csp="$(hdr content-security-policy main)"
  [ -n "$csp" ] || out "HDR-CSP-MISSING" "low" "$URL" "no Content-Security-Policy"
  if ! printf '%s' "$csp" | grep -qi 'frame-ancestors' && [ -z "$(hdr x-frame-options main)" ]; then
    out "HDR-CLICKJACKING" "medium" "$URL" "neither CSP frame-ancestors nor X-Frame-Options (confirm the page has sensitive actions)"
  fi
  [ -n "$(hdr x-content-type-options main)" ] || out "HDR-NOSNIFF-MISSING" "low" "$URL" "no X-Content-Type-Options: nosniff"
  [ -n "$(hdr referrer-policy main)" ] || out "HDR-REFERRER-POLICY-MISSING" "info" "$URL" "no Referrer-Policy"
  for h in server x-powered-by x-aspnet-version x-aspnetmvc-version x-generator; do
    v="$(hdr "$h" main)"
    printf '%s' "$v" | grep -q '[0-9]' && out "HDR-VERSION-DISCLOSURE" "low" "$URL" "$h: $v"
  done

  # ---- cookies -----------------------------------------------------------
  grep -i '^set-cookie:' "$TMP/main.h" 2>/dev/null | tr -d '\r' | while IFS= read -r c; do
    name="$(printf '%s' "$c" | sed -E 's/^[^:]*: *([^=]+)=.*/\1/')"
    miss=""
    printf '%s' "$c" | grep -qi '; *secure'   || miss="$miss Secure"
    printf '%s' "$c" | grep -qi '; *httponly' || miss="$miss HttpOnly"
    printf '%s' "$c" | grep -qi '; *samesite' || miss="$miss SameSite"
    [ -n "$miss" ] && out "COOKIE-FLAGS" "medium" "$URL" "cookie $name missing:$miss (HttpOnly may be intended for JS-read CSRF cookies)"
  done

  # ---- caching of the landing response ----------------------------------
  cc="$(hdr cache-control main)"
  printf '%s' "$cc" | grep -qi 'public' && out "CACHE-PUBLIC" "info" "$URL" "Cache-Control: $cc (fine for static pages; must not appear on authenticated responses)"

  # ---- CORS --------------------------------------------------------------
  req cors "$base/" -H "Origin: $PROBE_ORIGIN" >/dev/null
  acao="$(hdr access-control-allow-origin cors)"; acac="$(hdr access-control-allow-credentials cors)"
  if [ "$acao" = "$PROBE_ORIGIN" ]; then
    if printf '%s' "$acac" | grep -qi true; then
      out "CORS-REFLECT-CREDENTIALS" "high" "$URL" "reflects any Origin with Access-Control-Allow-Credentials: true"
    else
      out "CORS-REFLECT" "medium" "$URL" "reflects any Origin (no credentials)"
    fi
  fi
  req corsnull "$base/" -H "Origin: null" >/dev/null
  [ "$(hdr access-control-allow-origin corsnull)" = "null" ] && out "CORS-NULL-ORIGIN" "medium" "$URL" "allows Origin: null (sandboxed iframes, data: URLs)"

  # ---- plain HTTP --------------------------------------------------------
  case "$origin" in https://*)
    hcode="$(req plain "http://$host/" )"
    loc="$(hdr location plain)"
    case "$hcode" in
      000) : ;;
      301|302|307|308) printf '%s' "$loc" | grep -qi '^https://' || out "HTTP-NO-UPGRADE" "medium" "$URL" "http:// redirects to non-HTTPS: $loc" ;;
      *) out "HTTP-SERVED" "medium" "$URL" "http:// answers $hcode without redirecting to HTTPS" ;;
    esac;;
  esac

  # ---- TLS certificate ---------------------------------------------------
  case "$origin" in https://*)
    curl -s -o /dev/null --max-time 15 -A "$UA" "$origin/" 2>/dev/null; rc=$?
    case "$rc" in 35|51|58|60) out "TLS-CERT-INVALID" "high" "$URL" "certificate not trusted by curl (exit $rc: untrusted CA, wrong host name or handshake failure)";; esac
    exp="$(curl -sv -k -o /dev/null --max-time 15 -A "$UA" "$origin/" 2>&1 | sed -n 's/^\*  *expire date: *//p' | head -n1)"
    if [ -n "$exp" ]; then
      ee="$(date -d "$exp" +%s 2>/dev/null || true)"
      if [ -n "$ee" ]; then
        days=$(( (ee - $(date +%s)) / 86400 ))
        if [ "$days" -lt 0 ]; then out "TLS-CERT-EXPIRED" "high" "$URL" "certificate expired $exp"
        elif [ "$days" -lt 21 ]; then out "TLS-CERT-EXPIRING" "low" "$URL" "certificate expires in $days days ($exp)"; fi
      fi
    fi
    out "TLS-DEEP-CHECK" "info" "$URL" "protocols/ciphers not checked here - run: testssl.sh --quiet $host";;
  esac

  # ---- well-known and commonly exposed paths ----------------------------
  # path | what a 200 means | hint | body regex that confirms it (empty = status only)
  while IFS='|' read -r path meaning hint confirm; do
    [ -n "$path" ] || continue
    c="$(req wk "$origin$path")"
    [ "$c" = "200" ] || continue
    if [ -n "$confirm" ] && ! grep -Eqi -- "$confirm" "$TMP/wk.b" 2>/dev/null; then continue; fi
    label="$(printf '%s' "${path%%\?*}" | tr 'a-z/._' 'A-Z----' | tr -s '-' | sed 's/-$//')"
    out "EXPOSED$label" "$hint" "$origin$path" "$meaning"
  done <<'EOF'
/.git/HEAD|git metadata is public - source code and history can be downloaded|high|^ref:
/.env|environment file is public - likely credentials|high|^[A-Z_]+=
/.DS_Store|macOS folder index exposes file names|low|
/server-status|Apache mod_status is public|medium|Apache Server Status
/actuator/env|Spring Actuator env endpoint is public|high|propertySources
/actuator|Spring Actuator index is public|medium|_links
/debug/pprof/|Go pprof profiler is public|medium|profile
/metrics|metrics endpoint is public (check for internal data)|low|# (HELP|TYPE)
/swagger-ui/|Swagger UI is public (confirm this is intended)|info|swagger
/swagger.json|OpenAPI spec is public (confirm this is intended)|info|"(swagger|openapi)"
/openapi.json|OpenAPI spec is public (confirm this is intended)|info|"openapi"
/v3/api-docs|OpenAPI spec is public (confirm this is intended)|info|"openapi"
/graphql?query=%7B__typename%7D|GraphQL endpoint answers GET queries (check introspection and CSRF)|info|__typename
/robots.txt|robots.txt - read it for hidden paths|info|
/.well-known/security.txt|security.txt present (good)|info|Contact:
EOF
done

exit 0
