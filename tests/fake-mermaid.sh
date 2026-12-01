#!/bin/sh
# Stand-in for mermaid-ascii in tests: fails on "fail", otherwise draws a fixed box.
input=$(cat)
case "$input" in *fail*) echo "parse error" >&2; exit 1 ;; esac
printf '┌───┐     ┌───┐\n│ A ├────►│ B │\n└───┘     └───┘\n\n'
