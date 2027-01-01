#!/usr/bin/env bash
# PostToolUse hook (Write | Edit | MultiEdit).
# Any edited YAML must parse (all documents). Psych.parse_stream only builds
# the syntax tree, so hostile !ruby/object tags can't run code.
# This repo holds no Helm values any more (Task 4F): platform values live in infra-argocd
# base/ + clusters/, app values in each app's repo under deploy/, and those repos check their renders.
# Exit 2 = feed the error back to Claude.

input=$(cat)
f=$(jq -r '.tool_input.file_path // empty' <<<"$input")
[[ "$f" == *.yaml || "$f" == *.yml ]] || exit 0
[[ -f "$f" ]] || exit 0
root="${CLAUDE_PROJECT_DIR:-$(git -C "$(dirname "$f")" rev-parse --show-toplevel 2>/dev/null)}"
rel="${f#$root/}"

if command -v ruby >/dev/null; then
  if ! err=$(ruby -ryaml -e 'Psych.parse_stream(File.read(ARGV[0]))' "$f" 2>&1); then
    echo "YAML parse error in $rel:" >&2
    grep -v '^\s*from ' <<<"$err" | head -5 >&2
    exit 2
  fi
fi
exit 0
