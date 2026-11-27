#!/usr/bin/env bash
# Run every tests/test_*.gd headless; stop on first failure.
# A test also fails when Godot prints a SCRIPT ERROR (a crash can still exit 0).
cd "$(dirname "$0")/.." || exit 1
mkdir -p tests/out
# Build the global class cache (class_name scripts) before running tests.
godot --headless --path . --import >/dev/null 2>&1
for t in tests/test_*.gd; do
	echo "== $t"
	out=$(godot --headless --path . -s "$t" 2>&1)
	code=$?
	echo "$out" | grep -E "OK$|TEST FAILED|SCRIPT ERROR|Parse Error"
	if [ $code -ne 0 ] || echo "$out" | grep -q "SCRIPT ERROR"; then
		echo "FAILED: $t"
		exit 1
	fi
done
echo "ALL PASSED"
