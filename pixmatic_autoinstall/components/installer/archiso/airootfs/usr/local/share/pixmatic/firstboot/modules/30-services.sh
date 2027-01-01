# Servicios que solo hay que habilitar, los de Calamares (Cal §28) sin
# ModemManager (decisiones §3). NetworkManager lo activa el instalador, si está.
enable_unit systemd-timesyncd.service
enable_unit fstrim.timer
! installed avahi || enable_unit avahi-daemon.service
! installed bluez || enable_unit bluetooth.service
! installed cups || enable_unit cups.service
# Salvapantallas (decisiones §48): servicio de usuario. Con --global, sin sesión abierta;
# su override es de chezmoi
if installed waysaver; then
    systemctl --global enable waysaver.service
    is enabled "$(systemctl --global is-enabled waysaver.service)" waysaver.service
fi
