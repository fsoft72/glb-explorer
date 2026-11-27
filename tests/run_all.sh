#!/usr/bin/env bash
# Run every tests/test_*.gd headless; stop on first failure.
cd "$(dirname "$0")/.." || exit 1
mkdir -p tests/out
for t in tests/test_*.gd; do
	echo "== $t"
	godot --headless --path . -s "$t" || { echo "FAILED: $t"; exit 1; }
done
echo "ALL PASSED"
