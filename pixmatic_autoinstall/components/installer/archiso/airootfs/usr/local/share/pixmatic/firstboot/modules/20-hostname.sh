hostname="$(cfg hostname)"
hostnamectl set-hostname "${hostname}"
is "${hostname}" "$(cat /etc/hostname)" "hostname"

# Como Calamares (Cal §9). No hay comando ni directorio .d: se escribe entero
# (el del paquete filesystem solo trae comentarios).
cat > /etc/hosts <<EOF
# Standard host addresses
127.0.0.1  localhost
::1        localhost ip6-localhost ip6-loopback
ff02::1    ip6-allnodes
ff02::2    ip6-allrouters
# This host address
127.0.1.1  ${hostname}
EOF
