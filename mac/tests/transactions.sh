#!/bin/bash
set -eu
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
cp shared/library.sql "$dir/"
swiftc -D TRANSACTION_TEST mac/{Google,Service,Search,Storage,Covers}.swift mac/tests/Transactions.swift -o "$dir/test"
"$dir/test" --test-dir "$dir"
