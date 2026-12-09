#!/bin/sh
# A throwaway sshd for the app's own tests: one key, one user, no passwords,
# no PAM, and nothing in the system's configuration. It listens on the loopback
# and is gone with `sh tools/sshd-testbed.sh stop`.
#
#   sh tools/sshd-testbed.sh          start it (port 2222, or $PORT)
#   sh tools/sshd-testbed.sh stop     stop it
#   sh tools/sshd-testbed.sh print    where the key and the port are
set -eu

DIR=${DIR:-/tmp/herdr-sshd}
PORT=${PORT:-2222}
USER_NAME=${USER_NAME:-$(id -un)}

stop() {
    if [ -f "$DIR/sshd.pid" ]; then
        kill "$(cat "$DIR/sshd.pid")" 2>/dev/null || true
        rm -f "$DIR/sshd.pid"
    fi
    if [ -f "/tmp/herdr-sshd/sshd.pid" ] && [ "$DIR" != /tmp/herdr-sshd ]; then
        kill "$(cat /tmp/herdr-sshd/sshd.pid)" 2>/dev/null || true
        rm -f /tmp/herdr-sshd/sshd.pid
    fi
}

case ${1:-start} in
stop)
    stop
    exit 0
    ;;
print)
    echo "$DIR/clientkey $PORT $USER_NAME"
    exit 0
    ;;
start) ;;
*)
    echo "usage: $0 [start|stop|print]" >&2
    exit 2
    ;;
esac

stop
rm -rf "$DIR"
mkdir -p "$DIR"
chmod 700 "$DIR"

# Host key: the client pins it, which is the one check that matters here.
ssh-keygen -q -t ed25519 -N '' -f "$DIR/hostkey"
# The key this phone holds.
ssh-keygen -q -t ed25519 -N '' -f "$DIR/clientkey"
cp "$DIR/clientkey.pub" "$DIR/authorized_keys"
chmod 600 "$DIR/authorized_keys" "$DIR/hostkey" "$DIR/clientkey"

cat >"$DIR/sshd_config" <<EOF
Port $PORT
ListenAddress 127.0.0.1
HostKey $DIR/hostkey
PidFile $DIR/sshd.pid
AuthorizedKeysFile $DIR/authorized_keys
StrictModes no
PasswordAuthentication no
KbdInteractiveAuthentication no
PubkeyAuthentication yes
UsePAM no
PermitRootLogin no
AllowUsers $USER_NAME
LogLevel INFO
Subsystem sftp internal-sftp
EOF

/usr/sbin/sshd -f "$DIR/sshd_config" -E "$DIR/sshd.log"
sleep 0.3
echo "sshd listening on 127.0.0.1:$PORT as $USER_NAME · key $DIR/clientkey"
