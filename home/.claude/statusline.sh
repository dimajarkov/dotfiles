#!/bin/bash
set -euo pipefail

input=$(cat)
cwd=$(jq -r '.workspace.current_dir // .cwd // "."' <<<"$input")
model=$(jq -r '.model.display_name // .model.id // "Claude"' <<<"$input")
effort=$(jq -r '.effort.level // empty' <<<"$input")
context_percent=$(jq -r '.context_window.used_percentage // 0' <<<"$input")
context_size=$(jq -r '.context_window.context_window_size // 0' <<<"$input")
cost=$(jq -r '.cost.total_cost_usd // 0' <<<"$input")
pr_number=$(jq -r '.pr.number // empty' <<<"$input")

case "$cwd" in
  "$HOME") directory="~" ;;
  "$HOME"/*) directory="~/${cwd#"$HOME"/}" ;;
  *) directory="$cwd" ;;
esac

if [[ "$context_size" -ge 1000000 ]]; then
  context_window="$(awk -v n="$context_size" 'BEGIN { printf "%.1fm", n / 1000000 }')"
else
  context_window="$(awk -v n="$context_size" 'BEGIN { printf "%dk", n / 1000 }')"
fi

branch=$(git -C "$cwd" branch --show-current 2>/dev/null || true)
changed_files=$(git -C "$cwd" status --short 2>/dev/null | awk 'END { print NR + 0 }')
if [[ -n "$branch" ]]; then
  git_status="$branch · $changed_files changed"
  if [[ -n "$pr_number" ]]; then
    git_status+=" · PR #$pr_number"
  fi
else
  git_status=""
fi

model_status="$model"
if [[ -n "$effort" ]]; then
  model_status+=" · $effort effort"
fi

printf '%s · %s\n' "$directory" "$model_status"
printf '%s%%/%s context · $%.2f · %s\n' "$context_percent" "$context_window" "$cost" "$git_status"
