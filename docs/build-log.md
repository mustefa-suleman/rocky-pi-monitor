# Build log

## 1. Choose the OS

- Rocky Linux 10 SBC image: same `dnf`, SELinux, `firewalld` and `systemd` as RHEL. This matches RHCSA work.
- Raspberry Pi OS Lite: used only to prove that the hardware works.
- Fedora Server: rejected, because the footprint is too large for 1 GB of RAM.

## 2. Verify the hardware with Raspberry Pi OS Lite

Flash Pi OS Lite with `rpi-imager` on the ThinkPad. Set the hostname, user and SSH key in the imager settings.

```bash
ssh pi@<dhcp-ip> 'cat /proc/device-tree/model; free -h; vcgencmd bootloader_version'
```

Result: Pi 5 Model B Rev 1.1, 990 MiB RAM, bootloader from 2025-08-28.

## 3. Update the bootloader EEPROM

The EEPROM is on the board, not on the card. An update applies to every OS that boots later.

```bash
sudo apt update && sudo apt full-upgrade -y
sudo rpi-eeprom-update -a
sudo reboot
vcgencmd bootloader_version     # 2026-05-26
```

## 4. Write Rocky to a USB stick over the network

Pi OS keeps running from the SD card. The laptop decompresses the image, and `dd` writes it on the Pi.

```bash
sha256sum ~/Downloads/Rocky-10-SBC-RaspberryPi-10.1-20251122.2.aarch64.raw.xz
xz -dc ~/Downloads/Rocky-10-SBC-RaspberryPi-10.1-20251122.2.aarch64.raw.xz \
  | ssh pi@<pi-ip> 'sudo dd of=/dev/sda bs=4M conv=fsync status=progress'
```

Inspect the image before boot:

```bash
sudo mount /dev/sda1 /mnt/rockyboot && ls /mnt/rockyboot | grep 2712   # Pi 5 device trees present
sudo mount /dev/sda3 /mnt/rocky && ls /mnt/rocky/lib/modules           # 6.6.77 altarch kernel
```

The image README gives the first login: user `rocky`, password `rockylinux`. Root has no password.

## 5. Boot from USB with SD fallback

```bash
sudo rpi-eeprom-config --edit     # BOOT_ORDER=0xf14
sudo reboot
```

`0xf14` reads right to left: USB (4), then SD (1), then restart (f). A failed USB boot falls back to Pi OS.

First steps on Rocky:

```bash
sudo rootfs-expand
passwd
sudo hostnamectl set-hostname rpi5-rocky
sudo dnf upgrade --refresh        # 10.1 -> 10.2, kernel 6.6.77 -> 6.12.103
```

## 6. Move Rocky from USB to the microSD

Run on the Pi while it boots from USB. The SD card is not mounted.

```bash
lsblk
sudo dd if=/dev/sda of=/dev/mmcblk0 bs=4M conv=fsync oflag=direct status=progress
```

Remove the USB stick, boot from SD, then expand the root filesystem:

```bash
sudo rootfs-expand                # 28.8 GB -> 57.3 GB
```

## 7. Set a static IP

IP plan: DHCP pool `.11-.200`, Proxmox `.201`, VMs `.202-.229`, bare metal `.230-.239`, switch `.250`.

```bash
sudo nmcli con mod "Wired connection 1" ipv4.method manual \
  ipv4.addresses <pi-ip>/24 ipv4.gateway <gateway-ip> ipv4.dns <gateway-ip>
sudo nmcli con up "Wired connection 1"
```

## 8. Create a read-only API token on Proxmox

Run on the Proxmox host:

```bash
pveum user add monitor@pve
pveum user token add monitor@pve monitor --privsep 1
pveum acl modify / --tokens 'monitor@pve!monitor' --roles PVEAuditor
```

`--privsep 1` gives the token its own permissions, separate from the user. A new privsep token has no permissions until you grant it an ACL, which the last command does. The token is read-only (`PVEAuditor`) and can be revoked without touching the user.

Copy the Proxmox root CA to the Pi so the exporter can verify the Proxmox certificate:

```bash
# On the Pi
sudo install -d -m 755 /etc/pve-exporter
scp root@<proxmox-ip>:/etc/pve/pve-root-ca.pem /tmp/ && sudo install -m 644 /tmp/pve-root-ca.pem /etc/pve-exporter/
# TLS check: a 401 means the certificate verified; a certificate error means it did not
curl -s -o /dev/null -w '%{http_code}\n' --cacert /etc/pve-exporter/pve-root-ca.pem https://<proxmox-ip>:8006/api2/json/version
```

## 9. Run pve-exporter in Podman

Podman has no daemon, so it uses less RAM than Docker on a 1 GB board.

The container runs from a Quadlet file. systemd turns it into a normal service, and the image version is pinned so an update never happens by surprise.

```bash
sudo dnf install podman
sudo install -m 600 configs/pve-exporter/pve.yml.example /etc/pve-exporter/pve.yml   # add the token secret
sudo cp configs/systemd/pve-exporter.container /etc/containers/systemd/
sudo systemctl daemon-reload            # generates pve-exporter.service
sudo systemctl start pve-exporter       # Quadlet units are enabled by their [Install] section
curl -s 'localhost:9221/pve?target=<proxmox-ip>' | grep -c '^pve_'   # 566
```

To update the exporter, change the tag in the `Image=` line, then `daemon-reload` and `restart pve-exporter`.

## 10. Install Prometheus and node_exporter

```bash
sudo dnf install prometheus
sudo cp configs/prometheus/prometheus.yml /etc/prometheus/prometheus.yml
sudo systemctl enable --now prometheus
```

node_exporter is the upstream arm64 binary in `/usr/local/bin`, run by a system user with no login shell:

```bash
VER=<version>   # from github.com/prometheus/node_exporter/releases
BASE=https://github.com/prometheus/node_exporter/releases/download/v${VER}
curl -LO ${BASE}/node_exporter-${VER}.linux-arm64.tar.gz
curl -LO ${BASE}/sha256sums.txt
sha256sum -c --ignore-missing sha256sums.txt   # must print: OK
tar xzf node_exporter-${VER}.linux-arm64.tar.gz
sudo install -m 755 node_exporter-${VER}.linux-arm64/node_exporter /usr/local/bin/
sudo useradd -rs /sbin/nologin node_exporter
sudo cp configs/systemd/node_exporter.service /etc/systemd/system/
sudo systemctl daemon-reload && sudo systemctl enable --now node_exporter
```

## 11. Move Grafana to the workstation

Grafana used 243 MB (24 %) of the Pi's RAM. Grafana runs on the ThinkPad and reads Prometheus at `http://<pi-ip>:9090`.

```bash
# On the Pi
sudo systemctl disable --now grafana-server
sudo dnf remove grafana
# On the ThinkPad (CachyOS)
sudo pacman -S grafana
sudo sed -i 's/^;http_addr =.*/http_addr = 127.0.0.1/' /etc/grafana.ini
sudo systemctl enable --now grafana
```

Dashboards: 1860 (Node Exporter Full) and 10347 (Proxmox via Prometheus). A custom panel shows the CPU temperature in Fahrenheit:

```promql
node_hwmon_temp_celsius{job="pi", chip="thermal_thermal_zone0", sensor="temp0"} * 9 / 5 + 32
```

## 12. Harden the Pi

```bash
# SSH: key only, no root login
sudo cp configs/ssh/10-hardening.conf /etc/ssh/sshd_config.d/
sudo sshd -t && sudo systemctl reload sshd
ssh -o PubkeyAuthentication=no rocky@<pi-ip>   # must fail: Permission denied (publickey)

# IPv6: remove the public SLAAC address, keep link-local
sudo nmcli con modify "Wired connection 1" ipv6.method link-local
sudo nmcli con up "Wired connection 1"

# firewalld: SSH for the LAN, Prometheus only for the Grafana workstation
# Prometheus has no login, so anyone who can reach :9090 can read every metric.
# Give the ThinkPad a DHCP reservation on the router so its IP does not change.
GRAFANA_IP=<thinkpad-ip>
sudo firewall-cmd --permanent --remove-service=cockpit
sudo firewall-cmd --permanent --remove-service=dhcpv6-client
sudo firewall-cmd --permanent --remove-port=9090/tcp
sudo firewall-cmd --permanent --add-rich-rule="rule family=ipv4 source address=${GRAFANA_IP}/32 port port=9090 protocol=tcp accept"
sudo firewall-cmd --reload
sudo firewall-cmd --list-all            # ports: (none), rich rule for 9090
```

Test from another machine on the LAN: `curl -m 3 http://<pi-ip>:9090` must time out. From the ThinkPad it must answer.

Final listening ports:

```
127.0.0.1:9100   node_exporter
0.0.0.0:22       sshd (key only)
*:9090           prometheus (firewalld allows only the Grafana workstation)
127.0.0.1:9221   pve-exporter (Podman port forward, not shown by ss)
```

## 13. Rack the Pi

Mount the Pi in the DeskPi 10-inch 1U rack mount. Cable it to switch port 4 through the patch panel.
