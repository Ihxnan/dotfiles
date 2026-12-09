#!/usr/bin/env bash
set -euo pipefail
export PATH=/usr/bin:/bin

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
source "$repo_dir/archinstall.sh"
test_dir=$(mktemp -d)
trap 'rm -rf -- "$test_dir"' EXIT
awk '/^# Log file setup/ { exit } { print }' "$repo_dir/archinstall.sh" | bash -e
printf 'PASS: stdin entry used by curl | bash remains supported\n'

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
reject() {
    if ("$@") >"$test_dir/rejected.log" 2>&1; then
        fail "unexpected success: $*"
    fi
}

mkdir "$test_dir/efi"
require_uefi "$test_dir/efi"
reject require_uefi "$test_dir/missing"
printf 'PASS: BIOS boot is rejected\n'

# Model NSS users and groups without depending on the test host account list.
getent() {
    [[ ${test_getent_failure:-0} == 0 ]] || return 1
    case "$1:$2" in
        passwd:daemon|passwd:ftp|passwd:systemd-network|group:wheel|group:audio)
            printf 'existing entry\n'; return 0 ;;
        *) return 2 ;;
    esac
}
validate_install_username testuser
for username in root nobody daemon ftp systemd-network wheel audio -invalid 'has space'; do
    reject validate_install_username "$username"
done
test_getent_failure=1 reject validate_install_username testuser
username_line=$(awk '/^validate_install_username "\$USERNAME"/ { print NR }' "$repo_dir/archinstall.sh")
first_format_line=$(awk '/^[[:space:]]*(mkfs\.|sgdisk[[:space:]])/ { print NR; exit }' "$repo_dir/archinstall.sh")
[[ -n $username_line && $username_line -lt $first_format_line ]] || fail 'Username check must precede formatting.'
unset -f getent
printf 'PASS: user and group collisions and NSS errors are rejected before formatting\n'

# Run only the table-clearing command against a stub, never a real disk.
sgdisk() {
    [[ $# == 2 && $1 == --zap-all && $2 == /dev/testdisk ]] ||
        fail 'Fresh installation must clear both GPT and MBR.'
    touch "$test_dir/tables-cleared"
}
DISK=/dev/testdisk
eval "$(awk '/^[[:space:]]*sgdisk --zap/ { print }' "$repo_dir/archinstall.sh")"
[[ -f $test_dir/tables-cleared ]] || fail 'No partition table clearing command found.'
unset -f sgdisk
printf 'PASS: fresh installation clears GPT and MBR before partition creation\n'

# Fake device metadata; no real block devices are opened or modified.
readlink() {
    case ${*: -1} in
        /dev/efi-alias) printf '/dev/testdisk1\n' ;;
        *) printf '%s\n' "${*: -1}" ;;
    esac
}
require_partition() {
    [[ $1 == /dev/testdisk[123] ]] || die 'Not a test partition.'
}
lsblk() {
    case $2 in
        PKNAME) printf '%s\n' "${test_parent:-testdisk}" ;;
        FSTYPE)
            case $3 in
                /dev/testdisk1) printf 'vfat\n' ;;
                /dev/testdisk3) printf '%s\n' "${test_swap_type:-swap}" ;;
                *) printf 'btrfs\n' ;;
            esac ;;
        MOUNTPOINTS) printf '%s\n' "${test_mounts:-}" ;;
        *) return 1 ;;
    esac
}
validate_dual_partitions /dev/testdisk /dev/testdisk1 /dev/testdisk2 /dev/testdisk3
validate_dual_partitions /dev/testdisk /dev/testdisk1 /dev/testdisk2 ''
reject validate_dual_partitions /dev/testdisk /dev/testdisk1 /dev/efi-alias ''
reject validate_dual_partitions /dev/testdisk /dev/testdisk1 /dev/testdisk2 /dev/testdisk2
reject validate_dual_partitions /dev/testdisk /dev/testdisk1 /dev/testdisk ''
test_parent=otherdisk reject validate_dual_partitions /dev/testdisk /dev/testdisk1 /dev/testdisk2 ''
test_swap_type=ext4 reject validate_dual_partitions /dev/testdisk /dev/testdisk1 /dev/testdisk2 /dev/testdisk3
test_mounts=/mnt reject validate_dual_partitions /dev/testdisk /dev/testdisk1 /dev/testdisk2 ''
printf 'PASS: distinct partitions, aliases, parent disk, filesystem and mount checks\n'

arch-chroot() {
    [[ $1 == /test-root && $2 == chpasswd ]] || fail 'Unexpected password command.'
    cat > "$test_dir/credentials"
}
password=' spaces\and"quotes:$HOME:`id`:$(touch SENTINEL) '
set_install_password /test-root tester "$password"
printf 'tester:%s\n' "$password" > "$test_dir/expected"
cmp "$test_dir/expected" "$test_dir/credentials"
printf 'PASS: password bytes are preserved without shell evaluation\n'
arch-chroot() { return 43; }
reject set_install_password /test-root tester "$password"
printf 'PASS: chpasswd failure is returned to the installer\n'

arch-chroot() {
    printf '%s\n' "$*" >> "$test_dir/boot-commands"
    [[ $2 != grub-install ]] || return 42
}
reject install_bootloader /test-root fresh n Arch
[[ $(wc -l < "$test_dir/boot-commands") == 1 ]] || fail 'Continued after GRUB failure.'
printf 'PASS: GRUB failure stops later bootloader commands\n'

arch-chroot() { printf '%s\n' "$*" >> "$test_dir/boot-success"; }
install_bootloader /test-root dual
[[ $(wc -l < "$test_dir/boot-success") == 1 ]] || fail 'Dual boot changed the GRUB directory.'
install_bootloader /test-root fresh n 'Arch Linux'
grep -q -- '--boot-directory=/efi' "$test_dir/boot-success"
grep -q -- 'ln -s /efi/grub /boot/grub' "$test_dir/boot-success"
printf 'PASS: bootloader directory selection for both install modes\n'

swapon() {
    if [[ $1 == --show=NAME ]]; then
        printf '%s\n' "${test_active_swap:-}"
    else
        printf '%s\n' "$1" >> "$test_dir/swap-enabled"
    fi
}
activate_existing_swap /dev/testdisk3
test_active_swap=/dev/testdisk3 activate_existing_swap /dev/testdisk3
[[ $(wc -l < "$test_dir/swap-enabled") == 1 ]] || fail 'Active swap enabled twice.'
printf 'PASS: existing swap is activated without formatting or duplicate activation\n'

findmnt() { printf '%s\n' "${test_mount_targets:-/}"; }
mkdir "$test_dir/target"
require_empty_install_target "$test_dir/target"
test_mount_targets="$test_dir/target/home" reject require_empty_install_target "$test_dir/target"
touch "$test_dir/target/old-file"
reject require_empty_install_target "$test_dir/target"
printf 'PASS: occupied or nonempty installation root is rejected before formatting\n'

mkdir -p "$test_dir/newroot/etc"
genfstab() {
    printf 'UUID=root / btrfs defaults 0 0\nUUID=unrelated none swap defaults 0 0\n'
}
blkid() { printf '1234-abcd\n'; }
write_install_fstab "$test_dir/newroot" /dev/testdisk3
grep -q '^UUID=root / btrfs' "$test_dir/newroot/etc/fstab"
grep -q '^UUID=1234-abcd none swap' "$test_dir/newroot/etc/fstab"
! grep -q unrelated "$test_dir/newroot/etc/fstab"
write_install_fstab "$test_dir/newroot" ''
! grep -q swap "$test_dir/newroot/etc/fstab"
printf 'PASS: fstab includes only the explicitly selected swap\n'

printf 'HOOKS=(base udev block filesystems fsck)\n' > "$test_dir/mkinitcpio.conf"
configure_resume_hook "$test_dir/mkinitcpio.conf" resume=UUID=1234-abcd
grep -q 'block resume filesystems fsck)' "$test_dir/mkinitcpio.conf"
bash -n "$test_dir/mkinitcpio.conf"
configure_resume_hook "$test_dir/mkinitcpio.conf" resume=UUID=1234-abcd
[[ $(grep -o resume "$test_dir/mkinitcpio.conf" | wc -l) == 1 ]]
printf 'HOOKS=(base systemd block filesystems)\n' > "$test_dir/mkinitcpio.conf"
configure_resume_hook "$test_dir/mkinitcpio.conf" resume=UUID=1234-abcd
! grep -q resume "$test_dir/mkinitcpio.conf"
printf 'HOOKS=(base udev filesystems)\n' > "$test_dir/mkinitcpio.conf"
configure_resume_hook "$test_dir/mkinitcpio.conf" resume=UUID=1234-abcd
bash -n "$test_dir/mkinitcpio.conf"
printf 'PASS: resume hook works for busybox, is idempotent, and preserves systemd initramfs\n'
