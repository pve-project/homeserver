Sí. Resumen directo y tajante: **el DDNS debe apuntar a tu IP pública**; el **nginx reverse-proxy** (en un contenedor LXC) se encarga de distribuir **todo el tráfico HTTP/S** por hostname a los servicios internos. La **VPN no debe “pasar” por nginx**: la VPN escucha su propio puerto (ej. WireGuard UDP 51820) y el router la redirige directamente a la VM/container de la VPN.
Instalación propuesta (rápida, segura y separada): **nginx en LXC (Proxmox), servicios en VM Debian con Docker, VPN en VM dedicada**. Ahora el paso a paso con ejemplos y configs.

---

# 1) Planifica la topología (ejemplo)

* ISP → Router (NAT) → Proxmox host (bridge vmbr0)
* Proxmox:

  * LXC 100: `nginx-proxy` — IP: `192.168.1.100`
  * VM 200: `debian-docker` — IP: `192.168.1.110` (allí corre Nextcloud, Vaultwarden, etc. con Docker)
  * VM 210: `wg-vpn` — IP: `192.168.1.120` (WireGuard)
* DDNS (ej. `mi-dyndns.example.org`) apunta a tu IP pública.
* Router: reenviar 80/443 → `192.168.1.100` (nginx); reenviar UDP 51820 → `192.168.1.120`.

---

# 2) Preparar Proxmox y red

1. Actualiza Proxmox. Crea el bridge `vmbr0` (si no existe) y asegúrate de que VMs/LXCs obtengan IPs estáticas (o reserva via DHCP en el router).
2. Decide rango de red interna (ej. `192.168.1.0/24`) y asigna IP fijas a los tres nodos (nginx, docker-vm, vpn-vm).

---

# 3) Crear LXC para nginx (recomendado: Debian)

* GUI o `pct create ...` con plantilla Debian.
* Asigna IP `192.168.1.100`.
* Instala nginx + certbot:

```bash
apt update && apt upgrade -y
apt install nginx certbot python3-certbot-nginx -y
ufw allow 80,443/tcp
# configure UFW/iptables to allow only necessary
```

(Opcional: usar **Nginx Proxy Manager** si prefieres GUI; pero el flujo es el mismo).

---

# 4) Configuración básica de nginx (reverse proxy)

* Tu **DDNS** (o tu dominio real) apunta a la IP pública. Router redirige 80/443 a `192.168.1.100`.
* Ejemplo de server block para `nextcloud.midominio.tld`:

```nginx
# redir 80 -> https
server {
  listen 80;
  server_name nextcloud.example.com;
  location /.well-known/acme-challenge/ { root /var/www/letsencrypt; }
  return 301 https://$host$request_uri;
}

server {
  listen 443 ssl http2;
  server_name nextcloud.example.com;

  ssl_certificate /etc/letsencrypt/live/nextcloud.example.com/fullchain.pem;
  ssl_certificate_key /etc/letsencrypt/live/nextcloud.example.com/privkey.pem;
  add_header Strict-Transport-Security "max-age=63072000; includeSubDomains; preload" always;
  client_max_body_size 10G;

  location / {
    proxy_pass http://192.168.1.110:8080/;  # Docker app bind en la VM Docker
    proxy_set_header Host $host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
    proxy_http_version 1.1;
    proxy_buffering off;
  }
}
```

* Obtén certificados con Certbot:

```bash
certbot --nginx -d nextcloud.example.com -d otro.midominio.tld
```

(Para wildcard necesitarás challenge DNS).

---

# 5) Crear VM Debian + Docker para servicios

En la VM `192.168.1.110`:

```bash
apt update && apt upgrade -y
# Instalar Docker (ejemplo Debian)
apt install -y ca-certificates curl gnupg lsb-release
curl -fsSL https://download.docker.com/linux/debian/gpg | gpg --dearmor -o /usr/share/keyrings/docker-archive-keyring.gpg
echo "deb [signed-by=/usr/share/keyrings/docker-archive-keyring.gpg] https://download.docker.com/linux/debian $(lsb_release -cs) stable" \
  > /etc/apt/sources.list.d/docker.list
apt update
apt install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin
```

Decisión de exposición de puertos: **no publiques servicios al WAN** desde la VM. En docker-compose expondrás puertos al *host* (VM) y nginx los accederá por `192.168.1.110:PORT`. Mejor: publicar en puertos altos internos (ej. 8080) y permitir sólo conexiones desde `192.168.1.100` (nginx).

---

# 6) Ejemplo `docker-compose.yml` para Nextcloud (simple)

```yaml
version: '3.8'
services:
  db:
    image: mariadb:10.11
    restart: unless-stopped
    environment:
      MYSQL_ROOT_PASSWORD: ROOTPASS_STRONG
      MYSQL_DATABASE: nextcloud
      MYSQL_USER: nextcloud
      MYSQL_PASSWORD: NEXTCLOUD_DB_PASS
    volumes:
      - db_data:/var/lib/mysql

  redis:
    image: redis:7-alpine
    restart: unless-stopped
    volumes:
      - redis_data:/data

  app:
    image: nextcloud:apache
    restart: unless-stopped
    depends_on:
      - db
      - redis
    environment:
      MYSQL_HOST: db
      MYSQL_DATABASE: nextcloud
      MYSQL_USER: nextcloud
      MYSQL_PASSWORD: NEXTCLOUD_DB_PASS
      REDIS_HOST: redis
    volumes:
      - nextcloud_data:/var/www/html
    ports:
      - "8080:80"   # accesible sólo desde la LAN/NGINX

volumes:
  db_data:
  nextcloud_data:
  redis_data:
```

* En nginx proxy config apuntas a `http://192.168.1.110:8080`.

---

# 7) Nextcloud: ajustes para reverse proxy

En `config.php` (nextcloud config):

```php
'trusted_proxies' => ['192.168.1.100'],
'overwrite.cli.url' => 'https://nextcloud.example.com',
'overwritehost' => 'nextcloud.example.com',
'overwriteprotocol' => 'https',
```

Sin esto Nextcloud se quejará del proxy y redirecciones.

---

# 8) VPN: coloca en VM propia (recomendación firme)

**Recomiendo VM dedicada** para WireGuard (por aislamiento). Alternativa: LXC privilegiado con `NET_ADMIN`, pero VM = mejor seguridad.

Instalación básica WireGuard en `192.168.1.120`:

```bash
apt install wireguard -y
sysctl -w net.ipv4.ip_forward=1
# persistir editando /etc/sysctl.conf
```

Ejemplo `/etc/wireguard/wg0.conf`:

```
[Interface]
Address = 10.10.0.1/24
ListenPort = 51820
PrivateKey = <SERVER_PRIVATE_KEY>
PostUp = iptables -A FORWARD -i %i -j ACCEPT; iptables -t nat -A POSTROUTING -o eth0 -j MASQUERADE
PostDown = iptables -D FORWARD -i %i -j ACCEPT; iptables -t nat -D POSTROUTING -o eth0 -j MASQUERADE
```

Cliente ejemplo (`.conf`):

```
[Interface]
PrivateKey = <CLIENT_PRIVATE_KEY>
Address = 10.10.0.2/32
DNS = 10.10.0.1

[Peer]
PublicKey = <SERVER_PUBLIC_KEY>
Endpoint = tu-ddns.example.org:51820
AllowedIPs = 192.168.1.0/24  # o 0.0.0.0/0 si quieres full-tunnel
```

* Router: NAT UDP 51820 → `192.168.1.120`.
* Habilita `net.ipv4.ip_forward=1`.

**Importante**: si la VPN da acceso a tus servicios, client `AllowedIPs` debe incluir tu LAN (ej. `192.168.1.0/24`) o `0.0.0.0/0` si quieres todo el tráfico por VPN.

---

# 9) Firewalling y seguridad

* Router: expón lo mínimo (80,443,51820).
* En `nginx` LXC: permitir 80/443 desde WAN.
* En Docker-VM: **permitir sólo** tráfico desde nginx IP hacia puertos de aplicación (ej. `ufw allow from 192.168.1.100 to any port 8080`).
* En VPN-VM: permitir WG UDP.
* Usa Fail2ban en nginx y en servicios sensibles.
* SSH: usa keys, cambia puerto o restríngelo solo a LAN/VPN.
* Proxmox GUI: restringe acceso a LAN o usa firewall/2FA.

---

# 10) Certificados y DDNS

* DDNS actualiza tu IP pública. Usa DuckDNS/No-IP o un dominio real (Cloudflare recomendado si quieres wildcards y API).
* Certbot en nginx para obtener/renew: `certbot --nginx -d nextcloud.example.com`
* Si tienes múltiples subdominios, obtén cert por cada uno o usa wildcard via DNS-challenge.

---

# 11) Backups y mantenimiento

* Snapshots en Proxmox (antes de upgrades).
* Backups regulares de DB (mysqldump) y de `nextcloud_data`.
* Actualiza Docker images, sistema, Proxmox.

---

# 12) Pruebas rápidas (comprobaciones)

* Desde internet: `curl -vk https://nextcloud.example.com` → debe conectar y devolver HTTPS correcto.
* `ss -tunlp` en nginx LXC para ver 80/443.
* `wg` en VPN VM para ver peers.
* Desde cliente WG: `ping 192.168.1.110` (nextcloud VM) vía VPN.

---

# 13) Servicios extra a considerar (rápido)

* Vaultwarden (Bitwarden compatible), Home Assistant, Pi-hole (ad-block), Jellyfin/Emby — instalables igual en Docker; exponer por subdominio y nginx proxy.

---

# Resumen de decisiones (mi opinión, directo)

* **DDNS → publica IP**. Sí, nginx recibe 80/443 y hace el enrutamiento HTTP/S.
* **VPN NO por nginx**. VPN debe recibir su propio puerto directo; ponerla tras nginx complica todo y es innecesario.
* **nginx en LXC**: bien. Ligero y suficiente.
* **Servicios en VM Debian + Docker**: bien para separación y facilidad de containers.
* **VPN en VM dedicada**: **recomiendo** por aislamiento y seguridad.

---

Si quieres, te doy ahora:

* archivos listos para pegar: `docker-compose.yml` de Nextcloud + `nginx` conf + `wg0.conf` con tus dominios e IPs reemplazadas.
  Pega aquí: tu **dominio/DDNS**, las **IPs internas** que has asignado (`nginx`, `docker-vm`, `vpn-vm`) y si prefieres **WireGuard** o **OpenVPN**. Lo genero ya.
