installed ufw || return 0
# Como Calamares (Cal §30). Las políticas por defecto ya son deny incoming y
# allow outgoing. --force: sin preguntar por las conexiones SSH abiertas.
ufw --force enable
enable_unit ufw.service
grep -qx 'ENABLED=yes' /etc/ufw/ufw.conf || die "ufw not enabled"
