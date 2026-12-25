#!/bin/bash
# Plays the game with no window and checks that it works. Your best score isn't touched.
set -uo pipefail
cd "$(dirname "$0")"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
log="$work/log.txt"

[ -d midnight_getaway/.godot/imported ] || godot --headless --path midnight_getaway --import >/dev/null 2>&1

# A throwaway home folder keeps the test's scores out of your save. --quit-after stops a stuck test.
HOME="$work" godot --headless --path midnight_getaway --fixed-fps 60 --quit-after 30000 \
	res://tests/smoke_test.tscn >"$log" 2>&1
code=$?
grep -E '^(pass|FAIL|bot:|ALL PASSED|FAILED)' "$log"

if grep -qE 'SCRIPT ERROR|Parse Error' "$log"; then
	echo "Script errors:"
	grep -A3 -E 'SCRIPT ERROR|Parse Error' "$log" | head -40
	exit 1
fi
if [ $code -ne 0 ] || ! grep -q '^ALL PASSED' "$log"; then
	echo "Smoke test failed (exit $code). Last lines:"
	tail -15 "$log"
	exit 1
fi
