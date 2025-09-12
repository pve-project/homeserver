``` bash

#!/bin/bash

# -------------script para la creacion de contenedortes debian(En este caso con el servicio NGINX)-----------------
set -e # si hay fallos termina la ejecucion

#                   ---------------COLORES------------------------
# Definir códigos de color
ROJO='\033[0;31m'
VERDE='\033[0;32m'
AMARILLO='\033[0;33m'
AZUL='\033[0;34m'
PURPURA='\033[0;35m'
CIAN='\033[0;36m'
# Restablecer el color al final del texto
NC='\033[0m' 

#                   ---------------VARIABLES DEL SCRIPT------------------------
# Nombre del contenedor
CT_NAME="nginx-proxy"
# ID del contenedor (debe ser único en Proxmox)
CT_ID=101
# Plantilla del sistema operativo (El script proporciona una salida de las plantillas para copiar en la terminal.)
TEMPLATE=""
# IP del contenedor
IP="192.168.1.101/24"
# Gateway de la red
GATEWAY="192.168.1.1"
# Memoria RAM en MB
RAM=1024
# CPUs
CPUS=1
# Almacenamiento rootfs
STORAGE="local-lvm"

# Contraseña, funcion de verificacion de la contraseña.
pedir_passwd() {
    echo -e $CIAN
    read -s -p "Contraseña para el contenedor: " passwd1
    echo
    read -s -p "Repite contraseña Contraseña: " passwd2
    echo -e $NC
}
passwd=""
while true; do
    pedir_passwd
    if [[ "$passwd1" == "$passwd2" ]]; then
        passwd="$passwd1"
        echo
        echo -e  "${VERDE}Contraseña guardada correctamente. $NC"
        echo
        break
    else
        echo -e "${ROJO}❌ Las contraseñas no coinciden. Intenta de nuevo.$NC"
        echo
    fi
done

# seleccionar plantilla para la ceacion del contenedor
echo -e "${CIAN}Seleccionar la imagen para el contenedor....... $NC"
pveam list local
echo 
echo -e -n "${AMARILLO}Seleccionar plantilla de creacion: $NC"
read TEMPLATE

#                   -----------------------CREACION DEL CONTENDOR-----------------

# Crear contenedor LXC
pct create $CT_ID $TEMPLATE \
    --hostname $CT_NAME \
    --cores $CPUS \
    --memory $RAM \
    --net0 name=eth0,bridge=vmbr0,ip=$IP,gw=$GATEWAY \
    --storage $STORAGE \
    --swap 512 \
    --ostype debian \
    --password $passwd \
    --unprivileged 1 \
    --features nesting=1,keyctl=1

# Iniciar contenedor
pct start $CT_ID

# Instalar Nginx y Certbot
pct exec $CT_ID -- bash -c "apt update && apt upgrade -y && apt install -y nginx certbot python3-certbot-nginx"

# Habilitar Nginx
pct exec $CT_ID -- systemctl enable nginx
pct exec $CT_ID -- systemctl start nginx

echo
echo -e "Contenedor ${CIAN}$CT_NAME ($CT_ID) ${NC}creado e iniciado en ${CIAN}$IP"
echo -e "Instalado Nginx y Certbot. Ahora puedes configurar tus proxies inversos.$NC"

```
