# /etc/profile.d/zz-motd-status.sh
# Live status at login. The guard keeps output out of scp, rsync and Ansible sessions.
[ -t 1 ] || return
printf '  uptime  %s\n' "$(uptime -p)"
free -h --si | awk '/^Mem:/{printf "  mem     %s used / %s, %s available\n", $3, $2, $7}'
df -h / | awk 'NR==2{printf "  root    %s of %s (%s)\n", $3, $2, $5}'
awk '{printf "  temp    %.1f°C\n\n", $1/1000}' /sys/class/thermal/thermal_zone0/temp
