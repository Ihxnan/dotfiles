#!/usr/bin/env bash
set -euo pipefail
export PATH=/usr/bin:/bin
repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
test_dir=$(mktemp -d)
trap 'rm -rf -- "$test_dir"' EXIT
awk '/^sudo bash -s / { capture=1; next } capture && /^SYSTEM_SETUP$/ { exit } capture { print }' \
  "$repo_dir/run_onchange_after_setup-system.sh.tmpl" > "$test_dir/setup.sh"
test -s "$test_dir/setup.sh"
bash -n "$test_dir/setup.sh"
mkdir -p "$test_dir/bin" "$test_dir/root/etc/default"
printf 'unchanged boot options\n' > "$test_dir/root/etc/default/grub"
cp "$test_dir/root/etc/default/grub" "$test_dir/grub.before"
export SETUP_TEST_LOG="$test_dir/systemctl.log"
cat > "$test_dir/bin/systemctl" <<'MOCK'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$SETUP_TEST_LOG"
if [[ $1 == is-active ]]; then
  exit "${SETUP_TEST_ACTIVE:-1}"
fi
if [[ $1 == start ]]; then
  exit "${SETUP_TEST_START_RESULT:-0}"
fi
MOCK
chmod +x "$test_dir/bin/systemctl"
export PATH="$test_dir/bin:$PATH"

bash "$test_dir/setup.sh" "$test_dir/root"
grep -q -- '--root=.* enable chezmoi-disable-zswap.service' "$SETUP_TEST_LOG"
! grep -q '^start ' "$SETUP_TEST_LOG"
grep -q '^zram-size = ram$' "$test_dir/root/etc/systemd/zram-generator.conf.d/90-chezmoi.conf"
dns_config="$test_dir/root/etc/NetworkManager/conf.d/90-chezmoi-dns.conf"
grep -Fxq '[global-dns-domain-*]' "$dns_config"
grep -Fxq 'servers=1.1.1.1,1.0.0.1' "$dns_config"
unit="$test_dir/root/etc/systemd/system/chezmoi-disable-zswap.service"
grep -q '^Before=systemd-zram-setup@zram0.service swap.target$' "$unit"
cp -p "$unit" "$test_dir/unit.before"
cp -p "$dns_config" "$test_dir/dns.before"
printf 'PASS: offline configuration defers activation until boot\n'

mkdir -p "$test_dir/root/run/systemd/system"
: > "$SETUP_TEST_LOG"
SETUP_TEST_ACTIVE=0 bash "$test_dir/setup.sh" "$test_dir/root"
! grep -Eq '^(start|restart) ' "$SETUP_TEST_LOG"
[[ $(stat -c %Y "$unit") == $(stat -c %Y "$test_dir/unit.before") ]]
cmp "$test_dir/unit.before" "$unit"
cmp "$test_dir/dns.before" "$dns_config"
[[ $(stat -c %Y "$dns_config") == $(stat -c %Y "$test_dir/dns.before") ]]
cmp "$test_dir/grub.before" "$test_dir/root/etc/default/grub"
printf 'PASS: repeat setup preserves active ZRAM, existing files and boot options\n'

: > "$SETUP_TEST_LOG"
SETUP_TEST_ACTIVE=1 bash "$test_dir/setup.sh" "$test_dir/root"
grep -q '^start dev-zram0.swap$' "$SETUP_TEST_LOG"
if SETUP_TEST_START_RESULT=42 bash "$test_dir/setup.sh" "$test_dir/root"; then
  printf 'FAIL: ZRAM start failure was hidden\n' >&2
  exit 1
fi
printf 'PASS: inactive ZRAM starts and activation failures propagate\n'
