#!/usr/bin/env bash
# Run every tests/test_*.gd headless; stop on first failure.
cd "$(dirname "$0")/.." || exit 1
mkdir -p tests/out
# Build the global class cache (class_name scripts) before running tests.
godot --headless --path . --import >/dev/null 2>&1
for t in tests/test_*.gd; do
	echo "== $t"
	godot --headless --path . -s "$t" || { echo "FAILED: $t"; exit 1; }
done
echo "ALL PASSED"
