#!/usr/bin/env bash
set -euo pipefail

ARGS=()
SKIP_NEXT=0
for arg in "$@"; do
  if [ "$SKIP_NEXT" -eq 1 ]; then
    SKIP_NEXT=0
    continue
  fi

  if [ "$arg" = "--allow-paths" ]; then
    SKIP_NEXT=1
    continue
  fi

  ARGS+=("$arg")
done

node /Users/user/kenny/blockchain/SCtest/node_modules/solc/solc.js "${ARGS[@]}" | sed '/^>>>/d'
