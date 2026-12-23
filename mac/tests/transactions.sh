#!/bin/bash
set -eu
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
cp shared/library.sql "$dir/"
swiftc mac/{Service,Search,Storage,Covers}.swift mac/tests/Transactions.swift -o "$dir/test"
"$dir/test" --test-dir "$dir"
