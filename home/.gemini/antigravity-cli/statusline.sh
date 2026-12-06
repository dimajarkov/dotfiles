#!/bin/bash
set -euo pipefail

input=$(cat)
cwd=$(jq -r '.workspace.current_dir // .cwd // "."' <<<"$input")
model=$(jq -r '.model.display_name // .model.id // "Antigravity"' <<<"$input")
effort=$(jq -r '.model.effort // empty' <<<"$input")
context_percent=$(jq -r '.context_window.used_percentage // 0' <<<"$input" | awk '{ printf "%.0f", $1 }')
context_size=$(jq -r '.context_window.context_window_size // 0' <<<"$input")
cost=$(jq -r '.cost.total_usd // 0' <<<"$input" | awk '{ printf "%.2f", $1 }')
cost_estimated=$(jq -r '.cost.estimated // false' <<<"$input")
agent_state=$(jq -r '.agent_state // "idle"' <<<"$input")
cycle_mode=$(jq -r '.cycle_mode // empty' <<<"$input")
task_count=$(jq -r '.task_count // 0' <<<"$input")
subagent_count=$(jq -r '[.subagents[]? | select(.status == "running")] | length' <<<"$input")

case "$cwd" in
  "$HOME") directory="~" ;;
  "$HOME"/*) directory="~/${cwd#"$HOME"/}" ;;
  *) directory="$cwd" ;;
esac

if [[ "$context_size" -le 0 ]]; then
  context_window="?"
elif [[ "$context_size" -ge 1000000 ]]; then
  context_window="$(awk -v n="$context_size" 'BEGIN { printf "%.1fm", n / 1000000 }')"
else
  context_window="$(awk -v n="$context_size" 'BEGIN { printf "%dk", n / 1000 }')"
fi

branch=$(git -C "$cwd" branch --show-current 2>/dev/null || true)
changed_files=$(git -C "$cwd" status --short 2>/dev/null | awk 'END { print NR + 0 }')
if [[ -n "$branch" ]]; then
  git_status="$branch · $changed_files changed"
else
  git_status=""
fi

case "$agent_state" in
  working) state_label="WORKING"; state_color=$'\033[38;5;81m' ;;
  tool_use) state_label="TOOL"; state_color=$'\033[38;5;221m' ;;
  reviewing) state_label="REVIEW"; state_color=$'\033[38;5;141m' ;;
  authenticating) state_label="AUTH"; state_color=$'\033[38;5;203m' ;;
  initializing) state_label="STARTING"; state_color=$'\033[38;5;110m' ;;
  error) state_label="ERROR"; state_color=$'\033[38;5;203m' ;;
  *) state_label="READY"; state_color=$'\033[38;5;114m' ;;
esac

context_color=$'\033[38;5;114m'
if awk -v n="$context_percent" 'BEGIN { exit !(n >= 80) }'; then
  context_color=$'\033[38;5;203m'
elif awk -v n="$context_percent" 'BEGIN { exit !(n >= 60) }'; then
  context_color=$'\033[38;5;221m'
fi

model_status="$model"
if [[ -n "$effort" ]]; then
  model_key=$(printf '%s' "$model" | tr '[:lower:]' '[:upper:]')
  effort_key=$(printf '%s' "$effort" | tr '[:lower:]' '[:upper:]')
  if [[ "$model_key" != *" ($effort_key)" ]]; then
    model_status+=" · $effort"
  fi
fi
if [[ -n "$cycle_mode" ]]; then
  model_status+=" · $cycle_mode"
fi

usage="$context_percent%/$context_window context · \$$cost"
if [[ "$cost_estimated" == "true" ]]; then
  usage+=" est"
fi
activity_label=""
if [[ "$task_count" -gt 0 ]]; then
  task_label="$task_count tasks"
  if [[ "$task_count" -eq 1 ]]; then task_label="1 task"; fi
  activity_label="$task_label"
fi
if [[ "$subagent_count" -gt 0 ]]; then
  agent_label="$subagent_count agents"
  if [[ "$subagent_count" -eq 1 ]]; then agent_label="1 agent"; fi
  if [[ -n "$activity_label" ]]; then activity_label+=" · "; fi
  activity_label+="$agent_label"
fi
if [[ -n "$activity_label" ]]; then
  usage+=" · $activity_label"
fi

reset=$'\033[0m'
accent=$'\033[38;5;111m'
dim=$'\033[38;5;245m'
printf '%s%s%s · %s%s · %s%s\n' "$accent" "$directory" "$reset" "$model_status" "$dim" "$state_color" "$state_label$reset"
printf '%s%s%s · %s%s%s\n' "$context_color" "$usage" "$reset" "$dim" "$git_status" "$reset"
