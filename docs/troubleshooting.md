# Troubleshooting

Each entry gives the symptom, the cause and the fix.

## rpi-imager cannot write the card on Hyprland

- **Symptom:** `sudo rpi-imager` fails with `could not connect to display :0`. Without sudo, no password dialog appears.
- **Cause:** Hyprland has no polkit authentication agent. `sudo` also removes `WAYLAND_DISPLAY`, so Qt falls back to X11.
- **Fix:**
  ```bash
  sudo pacman -S hyprpolkitagent
  systemctl --user enable --now hyprpolkitagent.service
  ```

## "REMOTE HOST IDENTIFICATION HAS CHANGED" after a reflash

- **Cause:** A new OS makes new host keys. Two OSes on one IP give two different keys.
- **Fix:** Remove the old key with `ssh-keygen -R <ip>`. For two OSes on one IP, use `HostKeyAlias` in `~/.ssh/config`.

## Rocky does not boot from USB after the EEPROM update

- **Cause:** The EEPROM update reset `BOOT_ORDER` to `0xf461` (SD first).
- **Fix:** Set `BOOT_ORDER=0xf14` with `sudo rpi-eeprom-config --edit`. Check it with `vcgencmd bootloader_config`.

## Rocky does not appear as a new host in nmap

- **Cause:** Both OSes use the same NIC MAC address, so Rocky got the same DHCP lease (`.129`) as Pi OS.
- **Fix:** Look for the changed host key on the same IP.

## rootfs-expand warns about GPT space after the clone

- **Cause:** `dd` copied a 30 GB disk to a 58 GB card. The backup GPT header is not at the end of the card.
- **Fix:** None needed. `rootfs-expand` corrects the GPT and grows partition 3.

## microdnf: "Failed to create: /var/cache/yum/metadata"

- **Fix:** `sudo mkdir -p /var/cache/yum/metadata`

## Prometheus fails to start (exit status 2)

- **Cause:** `prometheus.yml` had two `scrape_configs:` keys and a missing `]`.
- **Fix:** Rewrite the file with one `scrape_configs:` list. Check it with `promtool check config /etc/prometheus/prometheus.yml`.

## pve-exporter returns HTTP 500 and "401 Unauthorized"

- **Cause 1:** The config was mounted at the wrong path in the container. The exporter reads `/etc/prometheus/pve.yml`.
- **Cause 2:** The token had privilege separation on (`privsep 1`) but no ACL of its own. A privsep token starts with no permissions.
- **Cause 3:** The secret in `pve.yml` did not match the token.
- **Fix:** Grant the token its own read-only ACL: `pveum acl modify / --tokens 'monitor@pve!monitor' --roles PVEAuditor`. (The first fix was `--privsep 0`, which works but gives the token every permission the user has.) Test the secret directly before you put it in the file:
  ```bash
  curl -sk -H 'Authorization: PVEAPIToken=monitor@pve!monitor=<secret>' \
    https://<proxmox-ip>:8006/api2/json/version
  ```
- **Note:** Port 9221 does not appear in `ss`. Rootful Podman forwards the port with nftables rules, not with a listening process.

## `sudo systemctl edit` opens nano, not vim

- **Cause:** `sudo` removes `SYSTEMD_EDITOR` from the environment.
- **Fix:** Add `Defaults env_keep += "EDITOR VISUAL SYSTEMD_EDITOR SUDO_EDITOR"` with `visudo`.

## node_exporter still listens on `*:9100`

- **Cause:** The unit file changed, but systemd still used the old version.
- **Fix:** `sudo systemctl daemon-reload && sudo systemctl restart node_exporter`

## Grafana on the Pi used 24 % of RAM

- **Fix:** Remove Grafana from the Pi. Run it on the workstation and point the data source at the Pi.

## Grafana data source: "dial tcp [::1]:9090: connection refused"

- **Cause:** The data source URL was `localhost`, which is the workstation, not the Pi.
- **Fix:** Set the URL to `http://<pi-ip>:9090`.

## Temperature panel shows "50 °F" for 50 °C

- **Cause:** The Grafana unit setting changes only the label.
- **Fix:** Convert in PromQL with `* 9 / 5 + 32`, then set the unit to Fahrenheit.

## The Pi had a public IPv6 address

- **Cause:** The ISP gateway gives every device a global `2600:` address with SLAAC. Only the gateway firewall protected the Pi.
- **Fix:** `sudo nmcli con modify "Wired connection 1" ipv6.method link-local`

## Direct cable to the laptop: no address on the Pi

- **Cause:** NetworkManager does not fall back to IPv4 link-local (`169.254.x.x`) by default. The work Wi-Fi also used `10.0.0.0/8`.
- **Fix:** Reach the Pi through its IPv6 link-local address. Use `172.16.0.0/24` for the direct link.
  ```bash
  ping -6 -c2 ff02::1%enp0s31f6
  ip -6 neigh show dev enp0s31f6
  ```
