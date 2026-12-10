#!/usr/bin/env bash
set -euo pipefail
export PATH=/usr/bin:/bin
repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
test_dir=$(mktemp -d)
trap 'rm -rf -- "$test_dir"' EXIT
awk '/^sudo bash -s / { capture=1; next } capture && /^GREETER_SETUP$/ { exit } capture { print }' \
  "$repo_dir/run_onchange_after_setup-greeter.sh.tmpl" > "$test_dir/setup.sh"
bash -n "$test_dir/setup.sh"
mkdir -p "$test_dir/bin" "$test_dir/root/etc/greetd" "$test_dir/root/etc/systemd/system"
mkdir -p "$test_dir/root/usr/lib/sysusers.d" "$test_dir/root/usr/lib/tmpfiles.d"
touch "$test_dir/root/usr/lib/sysusers.d/greetd.conf" "$test_dir/root/usr/lib/tmpfiles.d/dms-greeter.conf"
export GREETER_LOG="$test_dir/commands.log"
for command in systemctl systemd-sysusers systemd-tmpfiles; do
  cat > "$test_dir/bin/$command" <<'MOCK'
#!/usr/bin/env bash
printf '%s %s\n' "${0##*/}" "$*" >> "$GREETER_LOG"
if [[ ${GREETER_FAIL:-} == "${0##*/}" ]]; then exit 42; fi
MOCK
  chmod +x "$test_dir/bin/$command"
done
export PATH="$test_dir/bin:$PATH"
printf 'old configuration\n' > "$test_dir/root/etc/greetd/config.toml"
ln -s /usr/lib/systemd/system/sddm.service "$test_dir/root/etc/systemd/system/display-manager.service"
bash "$test_dir/setup.sh" "$test_dir/root"
grep -q 'command = "/usr/bin/dms-greeter --command niri"' "$test_dir/root/etc/greetd/config.toml"
grep -q 'old configuration' "$test_dir/root/etc/greetd/config.toml.pre-chezmoi"
grep -q 'disable sddm.service' "$GREETER_LOG"
grep -q 'enable --force greetd.service' "$GREETER_LOG"
grep -q 'set-default graphical.target' "$GREETER_LOG"
! grep -Eq -- '--now| restart | stop | start ' "$GREETER_LOG"
bash "$test_dir/setup.sh" "$test_dir/root"
grep -q 'old configuration' "$test_dir/root/etc/greetd/config.toml.pre-chezmoi"
: > "$GREETER_LOG"
if GREETER_FAIL=systemd-sysusers bash "$test_dir/setup.sh" "$test_dir/root"; then
  echo "FAIL: account setup failure was hidden" >&2; exit 1
fi
! grep -q systemctl "$GREETER_LOG"
echo "PASS: greeter configuration, backup, repeat setup, deferred activation and failure propagation"

cp "$test_dir/root/etc/greetd/config.toml" "$test_dir/preserved"
bash "$test_dir/setup.sh" "$test_dir/root"
cmp "$test_dir/preserved" "$test_dir/root/etc/greetd/config.toml"
rm "$test_dir/root/usr/lib/sysusers.d/greetd.conf"
if bash "$test_dir/setup.sh" "$test_dir/root"; then exit 1; fi
echo "PASS: existing Dux config preserved; missing package file rejected"
