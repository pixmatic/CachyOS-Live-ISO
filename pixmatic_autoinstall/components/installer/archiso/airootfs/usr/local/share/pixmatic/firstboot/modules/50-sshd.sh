installed openssh || return 0
# Desviación (decisiones §8): Calamares lo instala, pero no lo activa. Solo con
# claves: no hay contraseñas (decisiones §17), y la autenticación local no debe
# pedirse por la red. Con ufw activo, el puerto 22 queda bloqueado.
install -Dm644 /dev/stdin /etc/ssh/sshd_config.d/10-pixmatic.conf <<'EOF'
# pixmatic: solo claves (decisiones §17)
PasswordAuthentication no
KbdInteractiveAuthentication no
EOF
ssh-keygen -A > /dev/null   # sshd -T las necesita; las crearía sshdgenkeys
effective="$(sshd -T)"
for option in passwordauthentication kbdinteractiveauthentication; do
    grep -qix "${option} no" <<< "${effective}" || die "sshd: ${option} is not 'no'"
done
enable_unit sshd.service
