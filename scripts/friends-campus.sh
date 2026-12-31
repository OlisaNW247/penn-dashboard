#!/usr/bin/env bash
# The simulated campus for the friends feature
# (backend/scripts/friends-campus.ts). Arguments pass through:
#   bash scripts/friends-campus.sh [--seed N] [--students N] [--out report.json]
# No --allow-net: the run is in-process, and --cached-only keeps Deno from
# fetching a module either (run the backend tests once if the cache is empty).
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
deno="$(command -v deno || echo "$HOME/.deno/bin/deno")"

# Write permission only for the report, when one is asked for.
perms=(--allow-env)
args=("$@")
for ((i = 0; i < ${#args[@]}; i++)); do
  if [[ "${args[$i]}" == "--out" && -n "${args[$((i + 1))]:-}" ]]; then
    perms+=("--allow-write=${args[$((i + 1))]}")
  fi
done

exec "$deno" run --cached-only --config "$root/backend/deno.json" "${perms[@]}" \
  "$root/backend/scripts/friends-campus.ts" "$@"
