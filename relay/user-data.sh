#!/bin/bash
# First boot of the fsis-relay server (Debian 12 on Lightsail). infra/bin/relay.mjs fills in the admin
# public key and the relay script (relay/fsis-relay.sh) below. No secret is in here: the GitHub deploy
# key is made on the server and never leaves it.
set -eux
export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -y -q git curl jq unattended-upgrades
systemctl enable --now unattended-upgrades

# Admin login (the key's private half stays on the Mac Studio).
install -d -m 700 -o admin -g admin /home/admin/.ssh
echo '__ADMIN_KEY__' >> /home/admin/.ssh/authorized_keys
chown admin:admin /home/admin/.ssh/authorized_keys
chmod 600 /home/admin/.ssh/authorized_keys

# The relay user and its GitHub deploy key (write access to Deasus/fsis-relay only, added by hand).
id relay >/dev/null 2>&1 || useradd -m -s /bin/bash relay
install -d -m 700 -o relay -g relay /home/relay/.ssh
[ -f /home/relay/.ssh/id_ed25519 ] || sudo -u relay ssh-keygen -q -t ed25519 -N '' -C fsis-relay-deploy -f /home/relay/.ssh/id_ed25519
# GitHub's published ed25519 host key (api.github.com/meta).
echo 'github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl' > /home/relay/.ssh/known_hosts
chown relay:relay /home/relay/.ssh/known_hosts

cat > /usr/local/bin/fsis-relay <<'RELAY_SCRIPT_END'
__RELAY_SCRIPT__
RELAY_SCRIPT_END
chmod 755 /usr/local/bin/fsis-relay

cat > /etc/systemd/system/fsis-relay.service <<'UNIT_END'
[Unit]
Description=One FSIS Recall API call, pushed to Deasus/fsis-relay
Wants=network-online.target
After=network-online.target

[Service]
Type=oneshot
User=relay
ExecStart=/usr/local/bin/fsis-relay
TimeoutStartSec=300
UNIT_END

cat > /etc/systemd/system/fsis-relay.timer <<'UNIT_END'
[Unit]
Description=FSIS Recall API call at most every 6 hours

[Timer]
OnCalendar=*-*-* 00/6:20:00 UTC
Persistent=false

[Install]
WantedBy=timers.target
UNIT_END

systemctl daemon-reload
# The timer is enabled by hand once the deploy key is on GitHub (see README).
