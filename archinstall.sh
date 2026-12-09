#!/bin/bash

set -eo pipefail

die() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

require_uefi() {
    [[ -d ${1:-/sys/firmware/efi} ]] || die 'Boot the Arch ISO in UEFI mode before installing.'
}

validate_install_username() {
    local username=$1 database status
    [[ $username =~ ^[a-z_][a-z0-9_-]{0,31}$ && $username != root && $username != nobody ]] ||
        die 'Invalid or reserved username.'
    # Arch ISO already contains the base system accounts. Reject both existing
    # users and groups before formatting: useradd creates a matching user group.
    for database in passwd group; do
        if getent "$database" "$username" >/dev/null; then
            die "Username $username conflicts with an existing $database entry."
        else
            status=$?
            [[ $status == 2 ]] || die "Cannot inspect the $database database for $username."
        fi
    done
}

require_empty_install_target() {
    local target=${1%/} mounted mounts
    mounts=$(findmnt --raw --noheadings --output TARGET) || die 'Cannot inspect mounted filesystems.'
    while IFS= read -r mounted; do
        [[ $mounted != "$target" && $mounted != "$target/"* ]] ||
            die "$target contains mounted filesystems; unmount them before installing."
    done <<< "$mounts"
    [[ ! -d $target || -z $(ls -A -- "$target") ]] || die "$target is not empty."
}

write_install_fstab() {
    local target=$1 swap=${2:-} staging uuid
    staging=$(mktemp)
    if ! genfstab -U "$target" > "$staging"; then
        rm -f -- "$staging"
        return 1
    fi
    # genfstab enumerates all live-ISO swaps; include only our selected device.
    awk '$3 != "swap"' "$staging" > "$staging.filtered"
    rm -f -- "$staging"
    if [[ -n $swap ]]; then
        uuid=$(blkid -s UUID -o value "$swap") || { rm -f -- "$staging.filtered"; return 1; }
        [[ $uuid =~ ^[a-fA-F0-9-]+$ ]] || die 'Selected swap has no valid UUID.'
        printf '\nUUID=%s none swap defaults 0 0\n' "$uuid" >> "$staging.filtered"
    fi
    install -m 644 -- "$staging.filtered" "$target/etc/fstab"
    rm -f -- "$staging.filtered"
}

configure_resume_hook() {
    local config=$1 resume=${2:-} staging
    [[ -n $resume ]] || return 0
    staging=$(mktemp)
    if ! awk '
        /^[[:space:]]*HOOKS=\(/ {
            found=1
            if ($0 ~ /(^|[[:space:](])systemd([[:space:])]|$)/ ||
                $0 ~ /(^|[[:space:](])resume([[:space:])]|$)/) { print; next }
            if ($0 !~ /(^|[[:space:](])filesystems([[:space:])]|$)/) exit 2
            sub(/filesystems/, "resume filesystems", $0)
        }
        { print }
        END { if (!found) exit 2 }
    ' "$config" > "$staging"; then
        rm -f -- "$staging"
        die 'Cannot configure resume: expected a single-line HOOKS array with filesystems.'
    fi
    cat "$staging" > "$config"
    rm -f -- "$staging"
}

require_unmounted() {
    local mounts
    mounts=$(lsblk -nro MOUNTPOINTS "$1") || die "Cannot inspect mounts for $1."
    [[ -z ${mounts//[[:space:]]/} ]] ||
        die "$1 is mounted or active as swap; unmount/deactivate it before installing."
}

require_partition() {
    [[ -b $1 && $(lsblk -dnro TYPE "$1") == part ]] ||
        die "$1 must be a partition, not a whole disk."
}

validate_dual_partitions() {
    local disk=$1 efi=$2 root=$3 swap=${4:-} part parent
    disk=$(readlink -f -- "$disk")
    efi=$(readlink -f -- "$efi")
    root=$(readlink -f -- "$root")
    [[ -z $swap ]] || swap=$(readlink -f -- "$swap")
    [[ $efi != "$root" && ( -z $swap || ( $swap != "$efi" && $swap != "$root" ) ) ]] ||
        die 'EFI, ROOT and SWAP must be different partitions.'
    for part in "$efi" "$root" ${swap:+"$swap"}; do
        require_partition "$part"
        parent=$(lsblk -dnro PKNAME "$part")
        [[ $(readlink -f -- "/dev/$parent") == "$disk" ]] ||
            die "$part is not a partition of $disk."
    done
    [[ $(lsblk -dnro FSTYPE "$efi") == vfat ]] || die 'EFI must have a FAT filesystem.'
    [[ -z $swap || $(lsblk -dnro FSTYPE "$swap") == swap ]] ||
        die 'Select an existing swap partition, or leave SWAP empty.'
    require_unmounted "$efi"
    require_unmounted "$root"
}

activate_existing_swap() {
    # Preserve its UUID and do not enable an already active swap twice.
    local active active_swaps
    active_swaps=$(swapon --show=NAME --noheadings --raw) || return
    while IFS= read -r active; do
        [[ -z $active || $(readlink -f -- "$active") != "$1" ]] || return 0
    done <<< "$active_swaps"
    swapon "$1"
}

set_install_password() {
    printf '%s:%s\n' "$2" "$3" | arch-chroot "$1" chpasswd
}

install_bootloader() {
    local target=$1 mode=$2 removable=${3:-n} boot_id=${4:-Arch}
    local -a flags=(--target=x86_64-efi --efi-directory=/efi --recheck)
    if [[ $mode == dual ]]; then
        flags+=(--bootloader-id=Arch)
    else
        flags+=(--boot-directory=/efi)
        if [[ $removable == [Yy] ]]; then
            flags+=(--removable)
        else
            flags+=("--bootloader-id=$boot_id")
        fi
    fi
    arch-chroot "$target" grub-install "${flags[@]}" || return
    if [[ $mode != dual ]]; then
        arch-chroot "$target" ln -s /efi/grub /boot/grub
    fi
}

# Sourcing exposes only the helpers so tests never run the installer.
if [[ -n ${BASH_SOURCE[0]:-} && ${BASH_SOURCE[0]:-} != "$0" ]]; then
    return 0
fi

# Log file setup
ANSWERS_FILE=""
ERASE_DISK=""
NO_REBOOT=0
SKIP_REFLECTOR=0
while (( $# )); do
    case $1 in
        --answers-file) [[ $# -ge 2 ]] || die 'Missing answers file.'; ANSWERS_FILE=$2; shift 2 ;;
        --erase-disk) [[ $# -ge 2 ]] || die 'Missing disk.'; ERASE_DISK=$2; shift 2 ;;
        --no-reboot) NO_REBOOT=1; shift ;;
        --skip-reflector) SKIP_REFLECTOR=1; shift ;;
        *) die "Unknown option: $1" ;;
    esac
done
if [[ -n $ANSWERS_FILE ]]; then
    [[ -n $ERASE_DISK && -f $ANSWERS_FILE ]] || die '--answers-file requires a regular file and explicit --erase-disk DEVICE.'
    [[ $(stat -c %a -- "$ANSWERS_FILE") == 600 && $(stat -c %u -- "$ANSWERS_FILE") == 0 ]] || die 'Answers file must be root-owned with mode 600.'
fi
LOG_FILE="/tmp/archinstall.log"
exec > >(tee -a "$LOG_FILE")
exec 2>&1

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;36m'
BOLD='\033[0;1m'
NC='\033[0;0m'

echo -e "${BLUE}=== Installation started at $(date) ===${NC}"

if [[ ! -d /run/archiso ]]; then
    echo -e "${RED}Error: Please run this script in the Arch Linux ISO environment!${NC}"
    exit 1
fi
[[ $EUID == 0 ]] || die 'Run this script as root in the Arch ISO.'
require_uefi
[[ $(uname -m) == x86_64 ]] || die 'This installer requires x86_64.'

if ! ping -c 2 -W 3 ping.archlinux.org >/dev/null 2>&1; then
    echo -e "${RED}Error: No network connection detected!${NC}"
    echo -e "${YELLOW}Please ensure you have a network connection before running this script.${NC}"
    echo -e "${YELLOW}You can use 'iwctl' to connect to WiFi or 'ip link' to check network interfaces.${NC}"
    exit 1
fi

# Redirect stdin to terminal (required for curl ... | bash mode)
if [[ -n $ANSWERS_FILE ]]; then
    exec < "$ANSWERS_FILE"
else
    exec </dev/tty
fi

clear || true
echo -e "${BLUE}┌────────────────────────────────────────────────────┐${NC}"
echo -e "${BLUE}│             Arch Linux Auto Install                │${NC}"
echo -e "${BLUE}│          Automated Installation Script             │${NC}"
echo -e "${BLUE}└────────────────────────────────────────────────────┘${NC}"
echo ""

echo -e "${BOLD}${YELLOW}═══ Available Disks ═══${NC}"
lsblk -d -o NAME,SIZE,MODEL | grep -v loop
echo ""
echo -n -e "${BOLD}Target disk${NC} (default: ${YELLOW}/dev/sda${NC}): "
read -r DISK_INPUT
DISK="${DISK_INPUT:-/dev/sda}"

if [[ ! -b "$DISK" ]]; then
    echo -e "${RED}Error: $DISK is not a valid block device!${NC}"
    echo -e "${YELLOW}Available disks:${NC}"
    lsblk -d -o NAME,SIZE,MODEL | grep -v loop
    exit 1
fi
DISK=$(readlink -f -- "$DISK")
if [[ -n $ANSWERS_FILE ]]; then
    [[ $DISK == "$(readlink -f -- "$ERASE_DISK")" ]] || die 'Answers disk differs from explicit --erase-disk.'
fi
[[ $(lsblk -dnro TYPE "$DISK") == disk ]] || die 'Select a whole disk as the target disk.'

if [[ $DISK =~ nvme|mmcblk ]]; then
    DISK1="${DISK}p1"
    DISK2="${DISK}p2"
    DISK3="${DISK}p3"
else
    DISK1="${DISK}1"
    DISK2="${DISK}2"
    DISK3="${DISK}3"
fi

echo -e "\n${BOLD}${YELLOW}═══ System Info ═══${NC}"
echo -n "Hostname (default: archlinux): "
read -r HOSTNAME_INPUT
INSTALL_HOSTNAME="${HOSTNAME_INPUT:-archlinux}"
[[ $INSTALL_HOSTNAME =~ ^[a-zA-Z0-9]([a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$ ]] || die 'Invalid hostname.'

while [[ -z ${USERNAME_INPUT:-} ]]; do
    echo -n -e "Username (${BOLD}required${NC}): "
    read -r USERNAME_INPUT
    if [[ -z "$USERNAME_INPUT" ]]; then
        echo -e "${RED}Error: Username cannot be empty!${NC}"
    fi
done
USERNAME="$USERNAME_INPUT"
validate_install_username "$USERNAME"

while [[ -z ${PASSWORD_INPUT:-} ]]; do
    echo -n -e "Password (${BOLD}required${NC}): "
    IFS= read -r -s PASSWORD_INPUT
    if [[ -z "$PASSWORD_INPUT" ]]; then
        echo -e "\n${RED}Error: Password cannot be empty!${NC}"
    fi
done
PASSWORD="$PASSWORD_INPUT"

echo -n -e "\nTimezone (default: Asia/Shanghai): "
read -r TIMEZONE_INPUT
TIMEZONE="${TIMEZONE_INPUT:-Asia/Shanghai}"
[[ $TIMEZONE != /* && $TIMEZONE != *..* && -f /usr/share/zoneinfo/$TIMEZONE ]] || die 'Invalid timezone.'

echo -n "Add Chinese locale zh_CN.UTF-8? (y/N): "
read -r ADD_ZH_CN

echo -n "Swap partition size for hibernation (e.g., '8G', press Enter for auto = RAM size): "
read -r SWAP_SIZE_INPUT

echo -e "\n${BOLD}${YELLOW}═══ Install Mode ═══${NC}"
echo -n "Install alongside existing OS? (preserve partitions) (y/N): "
read -r DUAL_BOOT
[[ -z $ANSWERS_FILE || $DUAL_BOOT != [Yy] ]] || die 'Answers-file mode supports only explicitly confirmed fresh installs.'

if [[ $DUAL_BOOT == [Yy] ]]; then
    echo -e "\n${YELLOW}Current partition layout on $DISK:${NC}"
    lsblk -o NAME,SIZE,FSTYPE,LABEL "$DISK"
    echo ""
    echo -n "Existing EFI partition (e.g., $DISK1): "
    read -r EFI_PART_INPUT
    EFI_PART="${EFI_PART_INPUT}"
    echo -n "Target Arch ROOT partition (e.g., $DISK2): "
    read -r ROOT_PART_INPUT
    ROOT_PART="${ROOT_PART_INPUT}"
    echo -n "Existing SWAP partition (leave empty to skip): "
    read -r SWAP_PART

    validate_dual_partitions "$DISK" "$EFI_PART" "$ROOT_PART" "$SWAP_PART"
    EFI_PART=$(readlink -f -- "$EFI_PART")
    ROOT_PART=$(readlink -f -- "$ROOT_PART")
    [[ -z $SWAP_PART ]] || SWAP_PART=$(readlink -f -- "$SWAP_PART")
else
    require_unmounted "$DISK"
    echo -e "\n${YELLOW}=== GRUB Options ===${NC}"
    echo -e "${YELLOW}--removable writes to EFI/BOOT/BOOTX64.EFI (fallback path).${NC}"
    echo -e "${YELLOW}Recommended for removable disks or problematic UEFI firmware.${NC}"
    echo -n "Use --removable? (y/N): "
    read -r GRUB_REMOVABLE
    if [[ $GRUB_REMOVABLE != [Yy] ]]; then
        echo -n "Bootloader ID (default: Arch): "
        read -r GRUB_ID_INPUT
        GRUB_ID="${GRUB_ID_INPUT:-Arch}"
        [[ $GRUB_ID =~ ^[a-zA-Z0-9_-]+$ ]] || die 'Invalid bootloader ID.'
    fi
fi

# Detect RAM size for swap default
RAM_MB=$(free -m | awk '/^Mem:/{print $2}')
RAM_GB=$(((RAM_MB + 1023) / 1024))

# Calculate swap partition size
if [[ -z "$SWAP_SIZE_INPUT" ]]; then
    SWAP_SIZE_MB=$RAM_MB
else
    [[ $SWAP_SIZE_INPUT =~ ^([0-9]{1,8})([GgMm]?)$ ]] || die 'Invalid swap size; use a positive number with G or M.'
    SWAP_SIZE_MB=$((10#${BASH_REMATCH[1]}))
    [[ ${BASH_REMATCH[2]} == [Mm] ]] || SWAP_SIZE_MB=$((SWAP_SIZE_MB * 1024))
    (( SWAP_SIZE_MB > 0 )) || die 'Swap size must be positive.'
fi
if [[ $DUAL_BOOT != [Yy] ]]; then
    DISK_SIZE_MB=$(( $(blockdev --getsize64 "$DISK") / 1024 / 1024 ))
    (( DISK_SIZE_MB > SWAP_SIZE_MB + 512 + 4096 )) || die 'Disk is too small for EFI, swap and at least 4 GiB of root space.'
fi

echo -e "\n${BOLD}${YELLOW}═══ Configuration Summary ═══${NC}"
printf "  %-14s %b\n" "Disk" "${YELLOW}$DISK${NC}"
if [[ $DUAL_BOOT == [Yy] ]]; then
    printf "  %-14s %b\n" "Mode" "${YELLOW}Dual-boot${NC}"
    printf "  %-14s %b\n" "EFI" "${YELLOW}$EFI_PART${NC} (preserved)"
    printf "  %-14s %b\n" "ROOT" "${YELLOW}$ROOT_PART${NC} (will be formatted)"
else
    printf "  %-14s %b\n" "Mode" "${YELLOW}Fresh install${NC}"
    if [[ $GRUB_REMOVABLE == [Yy] ]]; then
        printf "  %-14s %b\n" "GRUB" "${YELLOW}--removable${NC}"
    else
        printf "  %-14s %b\n" "GRUB" "${YELLOW}--bootloader-id=$GRUB_ID${NC}"
    fi
fi
printf "  %-14s %b\n" "Hostname" "${YELLOW}$INSTALL_HOSTNAME${NC}"
printf "  %-14s %b\n" "User" "${YELLOW}$USERNAME${NC}"
printf "  %-14s %b\n" "Timezone" "${YELLOW}$TIMEZONE${NC}"
printf "  %-14s %b\n" "Locale" "${YELLOW}en_US.UTF-8${NC}"
if [[ $ADD_ZH_CN == [Yy] ]]; then
    printf "  %-14s %b\n" "zh_CN" "${YELLOW}Yes${NC}"
fi
if [[ $DUAL_BOOT == [Yy] && -n "$SWAP_PART" ]]; then
    printf "  %-14s %b\n" "Swap" "${YELLOW}$SWAP_PART${NC} (preserved)"
elif [[ $DUAL_BOOT == [Yy] ]]; then
    printf "  %-14s %b\n" "Swap" "${YELLOW}none (no hibernation)${NC}"
    GRUB_RESUME=""
else
    if [[ -z "$SWAP_SIZE_INPUT" ]]; then
        printf "  %-14s %b\n" "Swap" "${YELLOW}${RAM_GB}G (auto = RAM size)${NC}"
    else
        printf "  %-14s %b\n" "Swap" "${YELLOW}$SWAP_SIZE_INPUT${NC}"
    fi
fi

echo ""
echo -e "  ${RED}─── ⚠ WARNING ───${NC}"
if [[ $DUAL_BOOT == [Yy] ]]; then
    echo -e "  ${RED}$ROOT_PART will be formatted as Btrfs!${NC}"
    echo -e "  ${YELLOW}$EFI_PART${NC} (EFI, preserved)"
    if [[ -n "$SWAP_PART" ]]; then
        echo -e "  ${YELLOW}$SWAP_PART${NC} (swap, preserved including UUID)"
    fi
else
    echo -e "  ${RED}$DISK will be COMPLETELY FORMATTED, all data will be LOST!${NC}"
fi
echo -n "Confirm and continue? (y/N): "
read -r confirm
if [[ $confirm != [Yy] ]]; then
    echo -e "${RED}Installation cancelled.${NC}"
    exit 1
fi
require_empty_install_target /mnt

echo -e "\n${BOLD}${BLUE}─── Preparing ───${NC}"
echo -e "${BLUE}=== Detecting CPU vendor ===${NC}"
if grep -q GenuineIntel /proc/cpuinfo; then
    UCODE="intel-ucode"
elif grep -q AuthenticAMD /proc/cpuinfo; then
    UCODE="amd-ucode"
else
    UCODE="intel-ucode"
fi
echo -e "${GREEN}Detected CPU microcode package: $UCODE${NC}"

echo -e "${BLUE}=== Synchronizing system time ===${NC}"
timedatectl set-ntp true
echo -e "${GREEN}System time synchronized.${NC}"

echo -e "${BLUE}=== Configuring mirrors ===${NC}"
if (( ! SKIP_REFLECTOR )); then
    reflector -a 12 -c cn -f 10 --sort rate --save /etc/pacman.d/mirrorlist
fi
echo -e "${GREEN}Mirrors configured.${NC}"

echo -e "${BLUE}=== Updating keyring ===${NC}"
pacman -Sy --noconfirm archlinux-keyring
echo -e "${GREEN}Keyring updated.${NC}"

if [[ $DUAL_BOOT == [Yy] ]]; then

    echo -e "\n${BOLD}${BLUE}─── Partition & Mount ───${NC}"
    echo -e "${BLUE}=== Formatting ROOT partition ===${NC}"
    echo -e "${YELLOW}Formatting $ROOT_PART as Btrfs...${NC}"
    mkfs.btrfs -f "$ROOT_PART"
    echo -e "${GREEN}ROOT partition formatted.${NC}"

    echo -e "${YELLOW}Creating Btrfs subvolumes...${NC}"
    mount -t btrfs "$ROOT_PART" /mnt
    btrfs subvolume create /mnt/@
    btrfs subvolume create /mnt/@home
    umount /mnt
    echo -e "${GREEN}Btrfs subvolumes created (@ and @home).${NC}"

    echo -e "${BLUE}=== Mounting partitions ===${NC}"
    if [[ -n "$SWAP_PART" ]]; then
        activate_existing_swap "$SWAP_PART"
    fi
    mount -t btrfs -o subvol=/@,compress=zstd "$ROOT_PART" /mnt
    mount --mkdir -t btrfs -o subvol=/@home,compress=zstd "$ROOT_PART" /mnt/home
    mount --mkdir "$EFI_PART" /mnt/efi

else

    echo -e "${BLUE}=== Partitioning $DISK ===${NC}"

    echo -e "${YELLOW}Clearing disk partition table...${NC}"
    sgdisk --zap-all "$DISK"

    echo -e "${YELLOW}Waiting for kernel to reread partition table...${NC}"
    sleep 2

    echo -e "${YELLOW}Creating EFI partition (512MB)...${NC}"
    sgdisk -n 1:0:+512M -t 1:ef00 -c 1:"EFI" "$DISK"

    echo -e "${YELLOW}Creating SWAP partition (${SWAP_SIZE_MB}M)...${NC}"
    sgdisk -n "2:0:+${SWAP_SIZE_MB}M" -t 2:8200 -c 2:"SWAP" "$DISK"

    echo -e "${YELLOW}Creating ROOT partition...${NC}"
    sgdisk -n 3:0:0 -t 3:8300 -c 3:"ROOT" "$DISK"

    partprobe "$DISK"
    udevadm settle
    echo -e "${GREEN}Partition table created.${NC}"

    echo -e "\n${BOLD}${BLUE}─── Format & Mount ───${NC}"

    echo -e "${BLUE}=== Formatting partitions ===${NC}"
    echo -e "${YELLOW}Formatting EFI partition as FAT32...${NC}"
    mkfs.fat -F32 "$DISK1"
    echo -e "${GREEN}EFI partition formatted.${NC}"

    echo -e "${YELLOW}Formatting SWAP partition...${NC}"
    mkswap "$DISK2"
    echo -e "${GREEN}SWAP partition formatted.${NC}"

    echo -e "${YELLOW}Formatting ROOT partition as Btrfs...${NC}"
    mkfs.btrfs -f "$DISK3"
    echo -e "${GREEN}ROOT partition formatted.${NC}"

    echo -e "${YELLOW}Creating Btrfs subvolumes...${NC}"
    mount -t btrfs "$DISK3" /mnt
    btrfs subvolume create /mnt/@
    btrfs subvolume create /mnt/@home
    umount /mnt
    echo -e "${GREEN}Btrfs subvolumes created (@ and @home).${NC}"

    echo -e "${BLUE}=== Mounting partitions ===${NC}"
    swapon "$DISK2"
    mount -t btrfs -o subvol=/@,compress=zstd "$DISK3" /mnt
    mount --mkdir -t btrfs -o subvol=/@home,compress=zstd "$DISK3" /mnt/home
    mount --mkdir "$DISK1" /mnt/efi

fi

echo -e "\n${BOLD}${BLUE}─── Installing Base System ───${NC}"
echo -e "${GREEN}=== Installing base system ===${NC}"
DUAL_PKGS=()
if [[ $DUAL_BOOT == [Yy] ]]; then
    DUAL_PKGS+=(os-prober)
fi
pacstrap -K /mnt base linux-lts linux-zen linux-firmware btrfs-progs \
    grub efibootmgr networkmanager sudo git chezmoi "$UCODE" \
    "${DUAL_PKGS[@]}" --noconfirm

echo -e "${GREEN}=== Generating fstab ===${NC}"
if [[ $DUAL_BOOT == [Yy] ]]; then
    write_install_fstab /mnt "${SWAP_PART:-}"
else
    write_install_fstab /mnt "$DISK2"
fi

echo -e "\n${BOLD}${BLUE}─── System Config ───${NC}"
echo -e "${GREEN}=== Configuring system ===${NC}"
echo -e "${YELLOW}Configuring timezone...${NC}"
arch-chroot /mnt ln -sf "/usr/share/zoneinfo/$TIMEZONE" /etc/localtime
arch-chroot /mnt hwclock --systohc
echo -e "${GREEN}Timezone configured.${NC}"

echo -e "${YELLOW}Configuring locale...${NC}"
sed -i 's/^#en_US.UTF-8/en_US.UTF-8/' /mnt/etc/locale.gen
if [[ $ADD_ZH_CN == [Yy] ]]; then
    sed -i 's/^#zh_CN.UTF-8/zh_CN.UTF-8/' /mnt/etc/locale.gen
fi
printf 'LANG=en_US.UTF-8\n' > /mnt/etc/locale.conf
arch-chroot /mnt locale-gen
echo -e "${GREEN}Locale configured.${NC}"

echo -e "${YELLOW}Setting hostname and hosts...${NC}"
printf '%s\n' "$INSTALL_HOSTNAME" > /mnt/etc/hostname
printf '127.0.0.1\tlocalhost\n::1\t\tlocalhost\n127.0.1.1\t%s\n' "$INSTALL_HOSTNAME" > /mnt/etc/hosts
echo -e "${GREEN}Hostname and hosts configured.${NC}"

echo -e "${YELLOW}Setting root password...${NC}"
set_install_password /mnt root "$PASSWORD"
echo -e "${GREEN}Root password set.${NC}"

echo -e "${YELLOW}Creating user $USERNAME...${NC}"
arch-chroot /mnt useradd -m -G wheel -- "$USERNAME"
set_install_password /mnt "$USERNAME" "$PASSWORD"
unset PASSWORD PASSWORD_INPUT
echo -e "${GREEN}User $USERNAME created and added to wheel group.${NC}"

echo -e "${YELLOW}Configuring sudo...${NC}"
sed -i 's/^# %wheel ALL=(ALL:ALL) ALL/%wheel ALL=(ALL:ALL) ALL/' /mnt/etc/sudoers
arch-chroot /mnt visudo -c
echo -e "${GREEN}Sudo configured for wheel group.${NC}"

echo -e "\n${BOLD}${BLUE}─── Bootloader ───${NC}"
echo -e "${YELLOW}Installing GRUB bootloader...${NC}"
if [[ $DUAL_BOOT == [Yy] ]]; then
    install_bootloader /mnt dual
else
    install_bootloader /mnt fresh "$GRUB_REMOVABLE" "${GRUB_ID:-Arch}"
fi
echo -e "${GREEN}GRUB installed.${NC}"

echo -e "\n${BOLD}${BLUE}─── Memory & Swap ───${NC}"
echo -e "${YELLOW}Resolving swap partition...${NC}"
udevadm settle
if [[ $DUAL_BOOT == [Yy] && -n "$SWAP_PART" ]]; then
    SWAP_UUID=$(blkid -s UUID -o value "$SWAP_PART")
    GRUB_RESUME="resume=UUID=$SWAP_UUID"
    echo -e "Swap partition: ${YELLOW}$SWAP_PART (UUID: $SWAP_UUID)${NC}"
elif [[ $DUAL_BOOT == [Yy] ]]; then
    echo -e "${YELLOW}No swap partition, hibernation disabled.${NC}"
    GRUB_RESUME=""
else
    SWAP_UUID=$(blkid -s UUID -o value "$DISK2")
    GRUB_RESUME="resume=UUID=$SWAP_UUID"
    echo -e "Swap partition: ${YELLOW}$DISK2 (UUID: $SWAP_UUID)${NC}"
fi
echo -e "${GREEN}Swap partition resolved.${NC}"

echo -e "\n${BOLD}${BLUE}─── Kernel & Boot Params ───${NC}"
echo -e "${YELLOW}Configuring GRUB parameters...${NC}"
if [[ -n $GRUB_RESUME ]]; then
    # Keep the distribution defaults; only add the disk resume target.
    arch-chroot /mnt /bin/bash -e -s -- "$GRUB_RESUME" <<'CHROOT'
source /etc/default/grub
printf 'GRUB_CMDLINE_LINUX_DEFAULT=%q\n' "${GRUB_CMDLINE_LINUX_DEFAULT:-} $1" >> /etc/default/grub
CHROOT
fi
if [[ $DUAL_BOOT == [Yy] ]]; then
    sed -i '/^GRUB_DISABLE_OS_PROBER=/d' /mnt/etc/default/grub
    printf 'GRUB_DISABLE_OS_PROBER=false\n' >> /mnt/etc/default/grub
fi
echo -e "${GREEN}GRUB parameters optimized.${NC}"

echo -e "${YELLOW}Generating GRUB configuration...${NC}"
arch-chroot /mnt grub-mkconfig -o /boot/grub/grub.cfg
echo -e "${GREEN}GRUB configuration generated.${NC}"

echo -e "${YELLOW}Adding resume hook and rebuilding initramfs...${NC}"
configure_resume_hook /mnt/etc/mkinitcpio.conf "$GRUB_RESUME"
arch-chroot /mnt mkinitcpio -P
echo -e "${GREEN}Initramfs rebuilt with resume support.${NC}"

echo -e "${YELLOW}Enabling NetworkManager...${NC}"
arch-chroot /mnt systemctl enable NetworkManager
echo -e "${GREEN}NetworkManager enabled.${NC}"

echo -e "\n${BOLD}${BLUE}─── Installation Complete ───${NC}"
echo -e "${YELLOW}=== Installation completed ===${NC}"
cp "$LOG_FILE" /mnt/root/install.log
umount -R /mnt
echo -e "${GREEN}Installation finished successfully!${NC}"
printf '\nLog in as %s after reboot, then run:\n  chezmoi init ihxnan --apply\n\n' "$USERNAME"
if (( NO_REBOOT )); then
    exit 0
fi

echo -e "${YELLOW}System will reboot in 10 seconds...${NC}"
echo -e "${YELLOW}Press Enter to reboot immediately, or press 'n' to cancel.${NC}"

for i in $(seq 10 -1 1); do
    echo -ne "\r${BLUE}Rebooting in $i seconds...${NC}"
    if read -t 1 -n 1 input; then
        if [[ -z "$input" ]]; then
            echo -e "\n${GREEN}Rebooting immediately...${NC}"
            reboot
        elif [[ "$input" == [Nn] ]]; then
            echo -e "\n${YELLOW}Reboot cancelled.${NC}"
            echo -e "${YELLOW}You can reboot manually by running 'reboot' command.${NC}"
            exit 0
        fi
    fi
done

echo -e "\n${GREEN}Rebooting now...${NC}"
reboot
