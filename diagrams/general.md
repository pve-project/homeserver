# Topología Proxmox

```mermaid
graph TD
    ISP((ISP)) --> Router
    Router --> Proxmox[("Server Proxmox: (192.168.1.100)")]
    Proxmox --> LXC100["LXC 100: nginx-proxy (192.168.1.100)"]
    Proxmox --> VM200["VM 200: debian-docker (192.168.1.110)"]
    Proxmox --> VM210["VM 210: wg-vpn (192.168.1.120)"]
    LXC100 -->|HTTP/HTTPS| VM200
    Router -->|UDP 51820| VM210
