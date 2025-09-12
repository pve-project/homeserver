
- ISP → Router (NAT) → Proxmox host (bridge vmbr0)

- Proxmox:
  - LXC 100: nginx-proxy — IP: 192.168.1.100
  - VM 200: debian-docker — IP: 192.168.1.110 (allí corre Nextcloud, Vaultwarden, etc. con Docker)
  - VM 210: wg-vpn — IP: 192.168.1.120 (WireGuard)

- DDNS (ej. mi-dyndns.example.org) apunta a tu IP pública.

- Router: reenviar 80/443 → 192.168.1.100 (nginx); reenviar UDP 51820 → 192.168.1.120.
