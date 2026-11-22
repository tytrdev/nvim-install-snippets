#!/usr/bin/env bash
# Body of the GitHub Action: generate (timed), verify (timed), then handle an
# out-of-date README according to NIS_MODE. Runs locally too; see README.
set -euo pipefail
root=$(cd -- "$(dirname -- "$0")/.." && pwd)
bin="$root/bin/nvim-install-snippets"
spec=${NIS_SPEC:-install.spec.lua}
readme=${NIS_README:-README.md}
plugin=${NIS_PLUGIN:-.}
mode=${NIS_MODE:-check}
summary=${GITHUB_STEP_SUMMARY:-/dev/null}

now_ms() { perl -MTime::HiRes=time -e 'printf "%d\n", time * 1000'; }
note() { echo "$*"; echo "$*" >> "$summary"; }
budget() { # name elapsed limit
  if [ "$2" -gt "$3" ]; then
    note "::error::$1 took $2 ms, over the $3 ms budget"
    return 1
  fi
}

case "$mode" in check | commit | pr) ;; *) echo "::error::mode must be check, commit or pr, got '$mode'"; exit 1 ;; esac

status=0
echo "## nvim-install-snippets" >> "$summary"

# generate prints "updated <path>" for every file it rewrote: the README and,
# for the tabs layout, its pages and tab images.
t0=$(now_ms)
gen_out=$("$bin" generate --spec "$spec" --readme "$readme")
gen_ms=$(( $(now_ms) - t0 ))
echo "$gen_out"
updated=()
while IFS= read -r line; do
  case "$line" in "updated "*) updated+=("${line#updated }") ;; esac
done <<< "$gen_out"
note "- generate: ${gen_ms} ms (budget ${NIS_GENERATE_BUDGET_MS:-1000} ms)"
budget generate "$gen_ms" "${NIS_GENERATE_BUDGET_MS:-1000}" || status=1

if [ "${NIS_VERIFY:-true}" = "true" ]; then
  t0=$(now_ms)
  log=$(mktemp)
  if "$bin" verify --spec "$spec" --plugin "$plugin" 2>&1 | tee "$log"; then :; else status=1; fi
  ver_ms=$(( $(now_ms) - t0 ))
  if [ "${NIS_WARM:-}" = "true" ]; then
    note "- verify: ${ver_ms} ms, warm cache (budget ${NIS_VERIFY_BUDGET_MS:-15000} ms)"
    budget verify "$ver_ms" "${NIS_VERIFY_BUDGET_MS:-15000}" || status=1
  else
    note "- verify: ${ver_ms} ms, cold cache (budget not enforced)"
  fi
  { echo; echo '```'; cat "$log"; echo '```'; } >> "$summary"
fi

if [ "${#updated[@]}" -eq 0 ]; then
  note "- $readme is up to date"
  exit "$status"
fi

case "$mode" in
  check)
    git --no-pager diff -- "${updated[@]}" | head -100
    note "::error::out of date: ${updated[*]}; run \`nvim-install-snippets generate\` or use mode: commit"
    exit 1
    ;;
  commit | pr)
    if [ "$status" -ne 0 ]; then
      note "::error::not updating $readme because generate or verify failed"
      exit "$status"
    fi
    git config user.name "github-actions[bot]"
    git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
    ;;
esac

if [ "$mode" = commit ]; then
  git add -- "${updated[@]}"
  git commit -q -m "Update install snippets in $readme"
  git push -q
  note "- committed the updated $readme"
else
  branch="nvim-install-snippets/update-readme"
  base=$(git rev-parse --abbrev-ref HEAD)
  git checkout -q -B "$branch"
  git add -- "${updated[@]}"
  git commit -q -m "Update install snippets in $readme"
  git push -q -f origin "$branch"
  if [ -z "$(gh pr list --head "$branch" --state open --json number --jq '.[].number')" ]; then
    gh pr create --base "$base" --head "$branch" --title "Update install snippets" \
      --body "Regenerated from \`$spec\` by nvim-install-snippets. Every snippet passed verify."
  fi
  note "- opened or updated a pull request from $branch"
fi
