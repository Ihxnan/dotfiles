#!/usr/bin/env bash
set -euo pipefail
export PATH=/usr/bin:/bin

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
test_dir=$(mktemp -d)
trap 'rm -rf -- "$test_dir"' EXIT
awk '/^sudo bash -s / { capture=1; next } capture && /^BROWSER_SETUP$/ { exit } capture { print }' \
  "$repo_dir/run_onchange_after_setup-browser.sh.tmpl" > "$test_dir/setup.sh"
test -s "$test_dir/setup.sh"
bash -n "$test_dir/setup.sh"

bash "$test_dir/setup.sh" "$test_dir/root"
policy="$test_dir/root/etc/chromium/policies/managed/chezmoi-extensions.json"
jq -e '.ExtensionInstallForcelist == [
  "hfjbmagddngcpeloejdejnfgbamkjaeg;https://clients2.google.com/service/update2/crx",
  "cjnmckjndlpiamhfimnnjmnckgghkjbl;https://clients2.google.com/service/update2/crx",
  "gakohpplicjdhhfllilcjpfildodfnnn;https://clients2.google.com/service/update2/crx",
  "hhljbjodjdbjbggddjaidojnlmaobcpo;https://clients2.google.com/service/update2/crx",
  "dhdgffkkebhmkfjojejmpbldmpobfkfo;https://clients2.google.com/service/update2/crx"
]' "$policy" > /dev/null
[[ $(stat -c %a "$policy") == 644 ]]

before=$(stat -c %Y "$policy")
bash "$test_dir/setup.sh" "$test_dir/root"
[[ $(stat -c %Y "$policy") == "$before" ]]
printf 'PASS: Chromium policy installs five requested extensions and is idempotent\n'
