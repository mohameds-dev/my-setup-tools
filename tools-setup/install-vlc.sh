#!/bin/bash
# Installs VLC media player via apt and configures it as the default
# application for audio and video files.
set -euo pipefail

run_sudo() {
    if [ "$(id -u)" -eq 0 ]; then
        "$@"
    elif sudo -n true 2>/dev/null; then
        sudo "$@"
    elif [ -n "${DISPLAY:-}" ] && command -v zenity >/dev/null 2>&1; then
        local askpass
        askpass="$(mktemp)"
        cat <<'EOF' > "$askpass"
#!/bin/bash
zenity --password --title="VLC Setup: sudo password required" 2>/dev/null
EOF
        chmod +x "$askpass"
        SUDO_ASKPASS="$askpass" sudo -A "$@"
        local status=$?
        rm -f "$askpass"
        return $status
    elif [ -t 0 ]; then
        sudo "$@"
    else
        sudo "$@"
    fi
}

AUDIO_MIMES=(
    audio/aac
    audio/ac3
    audio/amr
    audio/amr-wb
    audio/basic
    audio/dv
    audio/eac3
    audio/flac
    audio/m4a
    audio/midi
    audio/mp1
    audio/mp2
    audio/mp3
    audio/mp4
    audio/mpeg
    audio/mpegurl
    audio/mpg
    audio/ogg
    audio/opus
    audio/scpls
    audio/vnd.dolby.heaac.1
    audio/vnd.dolby.heaac.2
    audio/vnd.dolby.mlp
    audio/vnd.dts
    audio/vnd.dts.hd
    audio/vnd.rn-realaudio
    audio/vorbis
    audio/wav
    audio/webm
    audio/x-aac
    audio/x-adpcm
    audio/x-aiff
    audio/x-ape
    audio/x-flac
    audio/x-gsm
    audio/x-it
    audio/x-m4a
    audio/x-matroska
    audio/x-mod
    audio/x-mp1
    audio/x-mp2
    audio/x-mp3
    audio/x-mpeg
    audio/x-mpegurl
    audio/x-mpg
    audio/x-ms-asf
    audio/x-ms-asx
    audio/x-ms-wax
    audio/x-ms-wma
    audio/x-musepack
    audio/x-pn-aiff
    audio/x-pn-au
    audio/x-pn-realaudio
    audio/x-pn-realaudio-plugin
    audio/x-pn-wav
    audio/x-real-audio
    audio/x-realaudio
    audio/x-s3m
    audio/x-scpls
    audio/x-shorten
    audio/x-speex
    audio/x-tta
    audio/x-vorbis
    audio/x-vorbis+ogg
    audio/x-wav
    audio/x-wavpack
    audio/x-xm
)

VIDEO_MIMES=(
    video/3gp
    video/3gpp
    video/3gpp2
    video/avi
    video/divx
    video/dv
    video/fli
    video/flv
    video/mp2t
    video/mp4
    video/mp4v-es
    video/mpeg
    video/mpeg-system
    video/msvideo
    video/ogg
    video/quicktime
    video/vnd.divx
    video/vnd.mpegurl
    video/vnd.rn-realvideo
    video/webm
    video/x-anim
    video/x-avi
    video/x-flc
    video/x-fli
    video/x-flv
    video/x-m4v
    video/x-matroska
    video/x-mpeg
    video/x-mpeg-system
    video/x-mpeg2
    video/x-ms-asf
    video/x-ms-asf-plugin
    video/x-ms-asx
    video/x-ms-wm
    video/x-ms-wmv
    video/x-ms-wmx
    video/x-ms-wvx
    video/x-msvideo
    video/x-nsv
    video/x-ogm
    video/x-ogm+ogg
    video/x-theora
    video/x-theora+ogg
)

configure_mime_defaults() {
    if ! command -v xdg-mime >/dev/null 2>&1; then
        echo "xdg-mime not found; skipping MIME associations."
        return 0
    fi

    local extra_mimes=()
    local search_dirs=()

    if [ -n "${XDG_DATA_HOME:-}" ]; then
        search_dirs+=("$XDG_DATA_HOME/applications")
    fi
    search_dirs+=("$HOME/.local/share/applications")

    IFS=':' read -ra dirs <<< "${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
    for d in "${dirs[@]}"; do
        search_dirs+=("$d/applications")
    done

    for dir in "${search_dirs[@]}"; do
        if [ -f "$dir/vlc.desktop" ]; then
            local desktop_mimes
            desktop_mimes="$(grep -E '^MimeType=' "$dir/vlc.desktop" 2>/dev/null | cut -d= -f2- | tr ';' '\n' | grep -v '^$' || true)"
            while IFS= read -r mime; do
                [ -n "$mime" ] && extra_mimes+=("$mime")
            done <<< "$desktop_mimes"
            break
        fi
    done

    # Collect unique MIME types to associate
    local all_mimes
    all_mimes="$(printf "%s\n" "${AUDIO_MIMES[@]}" "${VIDEO_MIMES[@]}" "${extra_mimes[@]}" | sort -u)"

    echo "Configuring VLC as default application for audio and video..."
    while IFS= read -r mime; do
        [ -n "$mime" ] || continue
        xdg-mime default vlc.desktop "$mime" 2>/dev/null || true
    done <<< "$all_mimes"
}

is_vlc_configured() {
    local mime_file="${XDG_CONFIG_HOME:-$HOME/.config}/mimeapps.list"
    [ -f "$mime_file" ] && grep -q "video/mp4=vlc.desktop" "$mime_file" && grep -q "audio/mpeg=vlc.desktop" "$mime_file"
}

VLC_INSTALLED=false
if command -v vlc >/dev/null 2>&1; then
    VLC_INSTALLED=true
fi

if [ "$VLC_INSTALLED" = true ] && is_vlc_configured; then
    echo "VLC is already installed ($(vlc --version 2>/dev/null | head -1 || echo 'vlc')) and configured for audio and video."
    exit 0
fi

if [ "$VLC_INSTALLED" = false ]; then
    echo "Installing VLC via apt..."
    run_sudo apt-get update -qq
    run_sudo apt-get install -y vlc
    echo "VLC installed successfully."
fi

configure_mime_defaults
echo "VLC is configured as the default player for audio and video."
