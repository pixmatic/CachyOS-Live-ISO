# Rango RGB completo por HDMI (decisiones §31). En automático, amdgpu envía el limitado en los
# modos de vídeo estándar, y con el televisor en «Completo» el negro se ve gris. Hyprland no
# tiene opción: se pone antes de que tome la pantalla, y se conserva hasta apagar.
installed libdrm || return 0   # proptest

install -Dm755 /dev/stdin /usr/local/lib/pixmatic/hdmi-full-range <<'EOF'
#!/bin/bash
# "Broadcast RGB" = Full en todas las salidas HDMI, tengan o no pantalla
set -euo pipefail
# amdgpu no va en el initramfs: al llegar aquí puede estar cargándose todavía
for (( i = 0; i < 80; i++ )); do
    props="$(proptest -M amdgpu 2> /dev/null)" && grep -q 'Broadcast RGB:' <<< "${props}" && break
    props=""
    sleep 0.1
done
[[ -n ${props} ]] || { echo "amdgpu is not ready" >&2; exit 1; }
found=0
while read -r connector property; do
    proptest -M amdgpu "${connector}" connector "${property}" 1 > /dev/null
    found=1
done < <(awk '
    /^[A-Za-z]+ [0-9]+/ { id = ($1 == "Connector" && /HDMI/) ? $2 : "" }
    id != "" && /Broadcast RGB:/ { print id, $1 }
' <<< "${props}")
(( found )) || { echo "no HDMI connector has the Broadcast RGB property" >&2; exit 1; }
EOF

# Sin nadie con la pantalla: tras Plymouth y antes de la sesión. Si falla, el arranque sigue
install -Dm644 /dev/stdin /etc/systemd/system/pixmatic-hdmi-full-range.service <<'EOF'
[Unit]
Description=Full RGB range over HDMI
After=plymouth-quit-wait.service
Before=getty@tty1.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/lib/pixmatic/hdmi-full-range
TimeoutStartSec=15

[Install]
WantedBy=multi-user.target
EOF
systemd-analyze verify /etc/systemd/system/pixmatic-hdmi-full-range.service
enable_unit pixmatic-hdmi-full-range.service
