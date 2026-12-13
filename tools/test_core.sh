#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
godot_bin="${1:-godot}"
if [[ ! -d engine/.git ]]; then
  git clone --no-checkout https://github.com/sterium-ai/deepholm.git engine
fi
git -C engine checkout --detach 5fec9a79b9291b1914ba476cc143611d42c30641
cp -R overlay/. engine/game/
"$godot_bin" --headless --path engine/game --import
failed=0
for test in engine/game/scripts/tests/test_skyfortress_*.gd; do
  name="$(basename "$test" .gd)"
  echo "=== $name ==="
  log="$(mktemp)"
  if ! "$godot_bin" --headless --path engine/game --script "res://scripts/tests/$name.gd" >"$log" 2>&1; then
    failed=1
  fi
  cat "$log"
  if ! grep -Fq "$name: PASS" "$log" || grep -Eq 'SCRIPT ERROR:|Parse Error:' "$log"; then
    failed=1
  fi
  rm -f "$log"
done
exit "$failed"
