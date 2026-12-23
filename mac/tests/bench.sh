#!/bin/bash
set -eu
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
cp shared/library.sql "$dir/"
swiftc -O mac/{Google,Service,Search,Storage,Covers}.swift mac/tests/Bench.swift -o "$dir/bench"
"$dir/bench" --test-dir "$dir"
