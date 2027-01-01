#!/usr/bin/env bash
# PostToolUse hook (Write | Edit | MultiEdit).
# 1. Any edited YAML must parse (all documents). Psych.parse_stream only builds
#    the syntax tree, so hostile !ruby/object tags can't run code.
# 2. clusters/<env>/values.yaml is pulled in by Argo CD (podinfo, at HEAD) and
#    rendered with infra-helm-charts/microservice. If that repo is checked out
#    next to this one, render the chart with the edited values. This catches
#    YAML/template errors; wrong types or unknown keys need a values.schema.json
#    in the chart (not there yet).
# 3. apps/<app>/values.yaml + values-<env>.yaml are the $values of the
#    infra-argocd apps/<app> Applications (chart microservice), route-<env>.yaml
#    of the same Applications' gateway-route source. Editing any of them renders
#    every env the way Argo CD does: values.yaml, then values-<env>.yaml.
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

charts="${HELM_CHARTS_DIR:-$root/../infra-helm-charts}"
if [[ "$rel" == clusters/*/values.yaml && -f "$charts/microservice/Chart.yaml" ]] && command -v helm >/dev/null; then
  if ! err=$(helm template ci "$charts/microservice" -f "$f" 2>&1 >/dev/null); then
    echo "helm template infra-helm-charts/microservice -f $rel failed:" >&2
    head -10 <<<"$err" >&2
    exit 2
  fi
fi

if [[ "$rel" == apps/*/*.yaml ]] && command -v helm >/dev/null; then
  app="$root/apps/$(cut -d/ -f2 <<<"$rel")"
  base="$(basename "$f")"
  if [[ ( "$base" == values.yaml || "$base" == values-*.yaml ) && -f "$charts/microservice/Chart.yaml" && -f "$app/values.yaml" ]]; then
    envs=("$app"/values-*.yaml)
    [[ -e "${envs[0]}" ]] || envs=()
    # values.yaml on its own too, when there is no env file yet
    (( ${#envs[@]} )) || envs=("")
    for env in "${envs[@]}"; do
      args=(-f "$app/values.yaml"); [[ -n "$env" ]] && args+=(-f "$env")
      if ! err=$(helm template ci "$charts/microservice" "${args[@]}" 2>&1 >/dev/null); then
        echo "helm template infra-helm-charts/microservice -f ${app#$root/}/values.yaml ${env:+-f ${env#$root/}} failed:" >&2
        head -10 <<<"$err" >&2
        exit 2
      fi
    done
  elif [[ "$base" == route-*.yaml && -f "$charts/gateway-route/Chart.yaml" ]]; then
    if ! err=$(helm template ci "$charts/gateway-route" -f "$f" 2>&1 >/dev/null); then
      echo "helm template infra-helm-charts/gateway-route -f $rel failed:" >&2
      head -10 <<<"$err" >&2
      exit 2
    fi
  fi
fi
exit 0
