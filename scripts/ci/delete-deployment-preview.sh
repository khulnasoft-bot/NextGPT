#!/usr/bin/env bash
set -euo pipefail

: "${VERCEL_TOKEN:?VERCEL_TOKEN must be set}"
: "${VERCEL_TEAM:?VERCEL_TEAM must be set}"
: "${META_TAG:?META_TAG must be set}"

cursor=""
deployments=()
while :; do
  args=(vercel ls --json --limit 100 --token="$VERCEL_TOKEN" --scope="$VERCEL_TEAM" --meta "base_hash=$META_TAG")
  if [[ -n "$cursor" ]]; then
    args+=(--next "$cursor")
  fi

  if ! listing=$("${args[@]}"); then
    echo "Failed to list deployments for metadata base_hash=$META_TAG" >&2
    exit 1
  fi

  page_ids=$(jq -r 'if type == "array" then .[] elif (.deployments? | type) == "array" then .deployments[] else error("unexpected Vercel response") end | .uid // .id // error("deployment missing ID")' <<< "$listing")
  while IFS= read -r deployment_id; do
    [[ -n "$deployment_id" ]] || continue
    if [[ ! "$deployment_id" =~ ^[[:alnum:]_-]+$ ]]; then
      echo "Unexpected deployment ID from Vercel CLI: $deployment_id" >&2
      exit 1
    fi
    deployments+=("$deployment_id")
  done <<< "$page_ids"

  next_cursor=$(jq -r '(.pagination? // {}) | .next? // empty' <<< "$listing")
  if [[ -z "$next_cursor" ]]; then
    break
  fi
  if [[ "$next_cursor" == "$cursor" ]]; then
    echo "Vercel CLI returned a repeated pagination cursor" >&2
    exit 1
  fi
  cursor="$next_cursor"
done

echo "META_TAG $META_TAG"
if (( ${#deployments[@]} == 0 )); then
  echo "No deployments found."
  exit 0
fi

for deployment_id in "${deployments[@]}"; do
  echo "Deleting $deployment_id"
  vercel remove "$deployment_id" --yes --token="$VERCEL_TOKEN" --scope="$VERCEL_TEAM"
done
