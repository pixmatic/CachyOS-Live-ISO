# Idioma, zona horaria y teclado, con las herramientas de systemd.
locale="$(cfg locale)"
xkbmap="$(cfg xkbmap)"
console_keymap="$(cfg console_keymap "${xkbmap}")"
timezone="$(cfg timezone)"

# localed activa el locale en locale.gen y ejecuta locale-gen si falta. en_US
# primero: Calamares lo genera siempre. Solo LANG: las LC_* que valen lo mismo
# sobran.
for lang in en_US.UTF-8 "${locale}"; do
    localectl set-locale "LANG=${lang}"
    locale -a | grep -qixF "${lang/UTF-8/utf8}" || die "locale ${lang} not generated"
done
is "LANG=${locale}" "$(cat /etc/locale.conf)" "locale.conf"

# El reloj del equipo ya va en UTC por defecto, sin /etc/adjtime
timedatectl set-timezone "${timezone}"
is "${timezone}" "$(timedatectl show -P Timezone)" "time zone"

# --no-convert: consola y X11 pueden ser distintos, y la conversión añadiría la
# opción terminate:ctrl_alt_bksp, que Calamares no pone
localectl --no-convert set-keymap "${console_keymap}"
localectl --no-convert set-x11-keymap "${xkbmap}" pc105
grep -qx "KEYMAP=\"\?${console_keymap}\"\?" /etc/vconsole.conf || die "KEYMAP not set in vconsole.conf"
grep -q "\"XkbLayout\" \"${xkbmap}\"" /etc/X11/xorg.conf.d/00-keyboard.conf || die "X11 keyboard not set"
