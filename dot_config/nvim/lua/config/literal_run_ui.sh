# Shared presentation helpers for the Bash runner. Program stdout never passes here.
_ui_columns() {
    local rows cols
    read -r rows cols < <(stty size 2>/dev/null </dev/tty) 2>/dev/null || cols=${COLUMNS:-80}
    [[ $cols =~ ^[0-9]+$ ]] && ((cols > 0)) || cols=80
    # Leave the last column free to avoid the terminal's pending autowrap state.
    _ui_width=$((cols > 1 ? cols - 1 : 1))
}

# Bash indexes UTF-8 characters under the user's UTF-8 locale. Account for CJK,
# combining accents and common emoji rather than counting bytes as display cells.
_ui_char_width() {
    local code
    printf -v code '%d' "'$1"
    _ui_char_cells=1
    if ((code < 32 || (code >= 0x7f && code < 0xa0) ||
        (code >= 0x300 && code <= 0x36f) ||
        (code >= 0x1ab0 && code <= 0x1aff) ||
        (code >= 0x1dc0 && code <= 0x1dff) ||
        (code >= 0x200b && code <= 0x200f) ||
        (code >= 0x202a && code <= 0x202e) ||
        (code >= 0x2060 && code <= 0x206f) ||
        (code >= 0x20d0 && code <= 0x20ff) ||
        (code >= 0xfe00 && code <= 0xfe0f) ||
        (code >= 0xfe20 && code <= 0xfe2f))); then
        _ui_char_cells=0
    elif ((code >= 0x1100 && (code <= 0x115f || code == 0x2329 || code == 0x232a ||
        (code >= 0x2e80 && code <= 0xa4cf && code != 0x303f) ||
        (code >= 0xac00 && code <= 0xd7a3) || (code >= 0xf900 && code <= 0xfaff) ||
        (code >= 0xfe10 && code <= 0xfe19) || (code >= 0xfe30 && code <= 0xfe6f) ||
        (code >= 0xff01 && code <= 0xff60) || (code >= 0xffe0 && code <= 0xffe6) ||
        (code >= 0x1f300 && code <= 0x1faff) || (code >= 0x20000 && code <= 0x3fffd)))); then
        _ui_char_cells=2
    fi
}

_ui_measure() {
    local text=$1 char i
    _ui_cells=0
    for ((i = 0; i < ${#text}; i++)); do
        char=${text:i:1}
        _ui_char_width "$char"
        ((_ui_cells += _ui_char_cells)) || :
    done
}

_ui_print() {
    printf '%b%s\033[0m\n' "$1" "$2"
}

_ui_msg() {
    local color=$1 text=$2 compact=${3:-} part char i cells last_space cut
    _ui_columns
    _ui_measure "$text"
    if ((_ui_cells > _ui_width)) && [[ -n $compact ]]; then
        text=$compact
    fi
    # Prefer word boundaries; long filenames and Chinese text break by cells.
    while [[ -n $text ]]; do
        cells=0 last_space=0 cut=0
        for ((i = 0; i < ${#text}; i++)); do
            char=${text:i:1}
            [[ $char == $'\n' ]] && break
            _ui_char_width "$char"
            ((cells + _ui_char_cells > _ui_width)) && break
            ((cells += _ui_char_cells)) || :
            cut=$((i + 1))
            [[ $char == ' ' ]] && last_space=$cut
        done
        if ((cut == ${#text})); then
            _ui_print "$color" "$text"
            return
        fi
        if [[ ${text:cut:1} == $'\n' ]]; then
            _ui_print "$color" "${text:0:cut}"
            text=${text:cut+1}
            continue
        fi
        if ((last_space > 0)); then
            _ui_measure "${text:0:last_space}"
            ((_ui_cells >= _ui_width / 2)) && cut=$last_space
        fi
        # A double-width glyph cannot fit into a single-cell window.
        if ((cut == 0)); then
            _ui_print "$color" '?'
            text=${text:1}
            continue
        fi
        part=${text:0:cut}
        _ui_print "$color" "${part% }"
        text=${text:cut}
    done
}

_ui_rule() {
    local color=$1 line='' i
    _ui_columns
    for ((i = 0; i < _ui_width; i++)); do line+='─'; done
    _ui_print "$color" "$line"
}

_ui_header() {
    local color=$1 tag=$2 file=$3 data=$4 macro=$5 checks=$6
    local title="[$tag] $file" prefix='' cells=0 char i row='' candidate item
    local -a options extra
    _ui_columns
    _ui_measure "$title"
    if ((_ui_cells > _ui_width)); then
        # Only the display title is abbreviated; actual source paths stay intact.
        for ((i = 0; i < ${#title}; i++)); do
            char=${title:i:1}
            _ui_char_width "$char"
            ((cells + _ui_char_cells > _ui_width - 1)) && break
            prefix+=$char
            ((cells += _ui_char_cells)) || :
        done
        title="$prefix…"
    fi
    _ui_print "$color" "$title"
    options=("$data" "$macro")
    IFS=',' read -r -a extra <<< "$checks"
    options+=("${extra[@]}")
    # Keep options intact and move whole options to the next row when needed.
    for item in "${options[@]}"; do
        item=${item# }
        [[ -n $item ]] || continue
        candidate=${row:+$row · }$item
        _ui_measure "$candidate"
        if ((_ui_cells > _ui_width)) && [[ -n $row ]]; then
            _ui_msg "$color" "$row"
            row=$item
        else
            row=$candidate
        fi
    done
    [[ -z $row ]] || _ui_msg "$color" "$row"
}
