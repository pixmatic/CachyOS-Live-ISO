# Sin audio por el HDMI de la gráfica: sin su driver, la tarjeta no existe para
# ninguna aplicación, tampoco para las que se saltan PipeWire (decisiones §32).
# El conversor USB usa snd_usb_audio. Tiene efecto tras el reinicio.
conf="/etc/modprobe.d/pixmatic-no-hdmi-audio.conf"
install -Dm644 /dev/stdin "${conf}" <<'EOF'
# Sin audio por el HDMI de la gráfica (el sonido sale por el conversor USB).
# El audio de la placa base, si se activa en la BIOS, puede necesitar este driver.
blacklist snd_hda_intel
EOF
modprobe --showconfig | grep -x 'blacklist snd_hda_intel' > /dev/null \
    || die "snd_hda_intel is not blacklisted"
