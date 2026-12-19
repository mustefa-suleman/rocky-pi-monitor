# rocky-pi-monitor

Out-of-band monitoring for a Proxmox homelab, running on a **Raspberry Pi 5 with only 1 GB of RAM**.

The Pi runs **Rocky Linux 10 for ARM**, built by the Rocky Linux [Alternative Architectures SIG](https://sig-altarch.rocky.page/) ([wiki](https://git.resf.org/sig_altarch/wiki)) for ARM boards. It is a separate failure domain: if the Proxmox host goes down, the monitoring stays up.

**Read:** [build log](docs/build-log.md), step by step, covering RHCSA topics on real hardware · [troubleshooting](docs/troubleshooting.md), real problems with root causes

<img src="docs/images/pi-rack.jpg" alt="Raspberry Pi 5 in a DeskPi 1U rack mount" width="700">

![Custom login banner](docs/images/motd-login.png)
*Custom login banner ([`configs/motd`](configs/motd)): host, OS, SELinux, failed units and the last 3 logins.*

## Working in 1 GB

| Decision | Why |
|---|---|
| Rocky SBC image, not Fedora Server | Smaller footprint, RHEL-compatible |
| Podman, not Docker | No daemon running in the background |
| Grafana on the workstation, not the Pi | Grafana alone used 243 MB (24 %) of the Pi's RAM |
| Nothing installed on Proxmox | pve-exporter on the Pi reads the Proxmox API |

![fastfetch on the Pi](docs/images/fastfetch.png)
*Rocky Linux 10.3 aarch64 on the AltArch kernel: 330 MiB of 990 MiB in use with the whole stack running.*

## Dashboards

![Grafana: Node Exporter Full for the Pi](docs/images/grafana-pi.png)
*The Pi: CPU, RAM, swap, disk and temperature (Node Exporter Full).*

![Grafana: Proxmox via Prometheus](docs/images/grafana-proxmox.png)
*The Proxmox host and its VMs, read through the API by pve-exporter.*

![Prometheus target health](docs/images/prometheus-targets.png)
*All three scrape jobs up.*

## Architecture

```
ThinkPad (CachyOS)                 Raspberry Pi 5 (Rocky 10.3)            Proxmox VE host
┌──────────────┐   :9090/tcp     ┌──────────────────────────────┐ :8006 ┌──────────────┐
│ Grafana      │ ──────────────► │ Prometheus                   │       │ PVE REST API │
│ (127.0.0.1)  │                 │  ├─ node_exporter 127.0.0.1  │       │ (untouched)  │
└──────────────┘                 │  └─ pve-exporter (Podman)    │ ────► │              │
                                 │       127.0.0.1:9221         │ HTTPS └──────────────┘
                                 └──────────────────────────────┘
```

## Security

| Control | How |
|---|---|
| SSH | Key only, no root login, no keyboard-interactive auth |
| Firewall | Prometheus `:9090` open only to the Grafana workstation (firewalld rich rule) |
| Exporters | Listen on `127.0.0.1` only |
| Proxmox API | Read-only token (`PVEAuditor`), TLS verified against the Proxmox CA |
| SELinux | Enforcing |
| Secrets | Only `*.example` files are committed |

## Hardware and OS

| Item | Value |
|---|---|
| Board | Raspberry Pi 5 Model B, 1 GB (990 MiB usable) |
| Storage | 58 GB microSD |
| OS | Rocky Linux 10.3, Raspberry Pi SBC image (AltArch SIG) |
| Kernel | `6.12.103-2.el10.altarch.aarch64+16k` |
| Rack | DeskPi 10-inch 1U rack mount |

## Results

- Prometheus scrapes 3 jobs: `pve`, `pi`, `prometheus`.
- pve-exporter returns 566 `pve_*` metrics from the Proxmox host.
- Grafana dashboards: Node Exporter Full (1860) for the Pi, Proxmox via Prometheus (10347).

## License

[MIT](LICENSE)
