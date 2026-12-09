#!/usr/bin/env bash
set -euo pipefail
repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/home with spaces"
export HOME="$tmp/home with spaces" YUN_TEST_CALLS="$tmp/calls"
export PATH="$tmp/bin:/usr/bin:/bin"
for name in ssh scp sshfs umount; do
    cat > "$tmp/bin/$name" <<'MOCK'
#!/usr/bin/env bash
printf '%s\0' "${0##*/}" "$@" >> "$YUN_TEST_CALLS"
exit "${YUN_TEST_EXIT:-0}"
MOCK
    chmod +x "$tmp/bin/$name"
done
touch "$HOME/local file"
bash "$repo/dot_local/bin/executable_yun" --upload "$HOME/local file" '/remote path'
bash "$repo/dot_local/bin/executable_yun" --download '/remote path' "$HOME/local copy"
bash "$repo/dot_local/bin/executable_yun" --mount
[[ -d $HOME/YUN ]]
cd /tmp
bash "$repo/dot_local/bin/executable_yun" --unmount
bash "$repo/dot_local/bin/executable_yun"
UV_CACHE_DIR=/tmp/chezmoi-uv-cache uv run --offline --no-project python - <<'PY'
import os
from pathlib import Path
home=os.environ['HOME']
actual=Path(os.environ['YUN_TEST_CALLS']).read_bytes().decode().split('\0')[:-1]
expected=['scp','-r','--',home+'/local file','ihxnan.xyz:/remote path',
          'scp','-r','--','ihxnan.xyz:/remote path',home+'/local copy',
          'sshfs','ihxnan.xyz:',home+'/YUN',
          'umount','--',home+'/YUN','ssh','ihxnan.xyz']
assert actual == expected, (actual, expected)
PY
before=$(wc -c < "$YUN_TEST_CALLS")
for args in '--mount extra' '--unmount extra' '--upload' '--download' '--uploadO'; do
    if bash "$repo/dot_local/bin/executable_yun" $args > /dev/null 2>&1; then
        echo "Unexpected success: $args" >&2
        exit 1
    fi
done
[[ $(wc -c < "$YUN_TEST_CALLS") == "$before" ]]
if YUN_TEST_EXIT=23 bash "$repo/dot_local/bin/executable_yun" --upload "$HOME/local file" target > /dev/null 2>&1; then
    echo 'Transfer failure was ignored' >&2
    exit 1
else
    [[ $? == 23 ]]
fi
echo 'PASS: user-relative mount/unmount, spaced arguments, invalid options and transfer failures'
