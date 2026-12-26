#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Installs a packaged swift-json into an empty directory and runs it there with an empty
# environment. Needs only sh, tar and coreutils, so it runs in a fresh system image:
#   docker run --rm --network none -v "$PWD:/w:ro" debian:12-slim sh /w/Scripts/test_cli_program.sh /w/swift-json-….tar.gz
set -eu
archive=$1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/opt" "$work/path" "$work/data"
tar -xzf "$archive" -C "$work/opt"
set -- "$work"/opt/*
[ $# -eq 1 ] || { echo "Expected one top directory"; exit 1; }
root=$1
# Homebrew and most people link the program into a directory on the path.
ln -s "$root/bin/swift-json" "$work/path/swift-json"
cd "$work/data"
count=0
# check NAME STATUS EXPECTED-OUTPUT ARGUMENT... (standard input: the document)
check() {
  name=$1 status=$2 expected=$3
  shift 3
  actual=0
  output=$(env -i "PATH=$work/path" swift-json "$@" 2>"$work/stderr") || actual=$?
  if [ "$actual" -ne "$status" ] || [ "$output" != "$expected" ]; then
    echo "FAILED $name: exit $actual, output: $output"; cat "$work/stderr"; exit 1
  fi
  count=$((count + 1))
}
version=$(basename "$root" | sed 's/^swift-json-//; s/-[a-z]*-[a-z0-9_]*$//')
check version 0 "swift-json $version" --version </dev/null
echo '[9007199254740993, 2.50]' >numbers.json
check exact-numbers 0 '[9007199254740993,2.50]' format --compact <numbers.json
printf '{"type":"object","required":["id"],"properties":{"id":{"format":"email","type":"string"}}}' >schema.json
# The schema commands read the official meta-schemas from the files next to the program.
echo '{"id":"a@example.com"}' >valid.json
echo '{}' >invalid.json
check schema-valid 0 '{
  "valid": true,
  "issues": [],
  "truncated": false
}' validate --schema schema.json valid.json
env -i "PATH=$work/path" swift-json validate --schema schema.json invalid.json >/dev/null 2>&1 && { echo "FAILED schema-invalid"; exit 1; }
check schema-infer 0 '{"$schema":"https://json-schema.org/draft/2020-12/schema","type":"object","properties":{"id":{"type":"string"}},"required":["id"]}' schema infer --compact valid.json
env -i "PATH=$work/path" swift-json schema example schema.json >example.json
check schema-example 0 '{
  "valid": true,
  "issues": [],
  "truncated": false
}' validate --schema schema.json example.json
env -i "PATH=$work/path" swift-json types valid.json | grep -q 'struct Root' || { echo "FAILED types"; exit 1; }
echo '{"b":[1,2]}' >input.json
check query 0 '3' query '.b | add' <input.json
check jsonpath 0 '{"path":"$['"'b'"'][1]","value":2}' jsonpath '$.b[1]' <input.json
echo '{' >malformed.json
check malformed 5 '' format malformed.json
check output-file 0 '' render --output page.html valid.json
[ -s page.html ]
for shell in bash zsh fish; do
  case $shell in
    bash) file=share/bash-completion/completions/swift-json ;;
    zsh) file=share/zsh/site-functions/_swift-json ;;
    fish) file=share/fish/vendor_completions.d/swift-json.fish ;;
  esac
  [ "$(env -i "PATH=$work/path" swift-json completions $shell)" = "$(cat "$root/$file")" ]
  if command -v $shell >/dev/null 2>&1; then $shell -n "$root/$file"; fi
done
[ -s "$root/LICENSE" ] && [ -s "$root/NOTICE" ]
echo "CLI_PROGRAM passed checks=$count version=$version system=$(uname -sm)"
