#!/bin/bash
# Multi-user load test — GNU AI workspace
# N users (default 30) created on the host, each runs in parallel:
#   launch_inference.py init + inbox + db put + db get
# M concurrent /db writes in the Hurd VM (default 20).
set -u
N=${1:-30}
M=${2:-20}
SCRIPT_SRC="${SCRIPT_SRC:-/home/claire/launch_inference.py}"
LOG=/tmp/loadtest-$$.log
: > "$LOG"

echo "== création de $N utilisateurs (load01..load$(printf %02d $N))"
for i in $(seq 1 $N); do
  u=$(printf "load%02d" $i)
  id "$u" >/dev/null 2>&1 || sudo useradd -m -s /bin/bash "$u"
  sudo cp "$SCRIPT_SRC" "/home/$u/" 2>/dev/null
  sudo chown "$u:$u" "/home/$u/launch_inference.py" 2>/dev/null
done

one_user() {
  i=$1; u=$(printf "load%02d" $i)
  {
    sudo -u "$u" python3 "/home/$u/launch_inference.py" init
    sudo -u "$u" python3 "/home/$u/launch_inference.py" inbox "note charge $u"
    sudo -u "$u" python3 "/home/$u/launch_inference.py" db put contexte "user" "$u"
    sudo -u "$u" python3 "/home/$u/launch_inference.py" db get contexte | tail -1
  } >> "$LOG" 2>&1
  echo "$u ok" >&2
}

echo "== phase 1 : $N utilisateurs concurrents (xargs -P $N)"
T0=$(date +%s.%N)
seq 1 $N | xargs -P "$N" -I{} bash -c "$(declare -f one_user); one_user {}" 2>/dev/null
T1=$(date +%s.%N)
echo "phase 1 : $(echo "$T1 - $T0" | bc)s pour $N utilisateurs"

echo "== phase 2 : $M écritures /db concurrentes dans la VM Hurd"
# Host key pinned per VM (accept-new on first connect, refused on
# change) - never StrictHostKeyChecking=no + /dev/null (MITM).
VMSSH="ssh -i $HOME/.ssh/hurd_vm_ed25519 -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=${HURD_VM_KNOWN_HOSTS:-$HOME/.ssh/hurd_vm_known_hosts} -o ConnectTimeout=15 -p 2222 root@127.0.0.1"
vm_put() {
  i=$1
  printf "/db put loadtest-util-%02d contenu-charge-%02d\n/quit\n" "$i" "$i" \
    | timeout 90 $VMSSH "/root/inference-translator/src/inference --batch - --db /db" 2>/dev/null \
    | grep -c "enregistré dans /db"
}
T0=$(date +%s.%N)
seq 1 $M | xargs -P "$M" -I{} bash -c "$(declare -f vm_put); vm_put {}" > /tmp/loadtest-vm-$$.txt 2>/dev/null
T1=$(date +%s.%N)
OK=$(grep -c '^1$' /tmp/loadtest-vm-$$.txt 2>/dev/null || echo 0)
echo "phase 2 : $OK/$M écritures /db réussies en $(echo "$T1 - $T0" | bc)s"

echo "== vérification : chaque utilisateur retrouve SA valeur"
FAIL=0
for i in $(seq 1 $N); do
  u=$(printf "load%02d" $i)
  v=$(sudo -u "$u" python3 "/home/$u/launch_inference.py" db get contexte 2>/dev/null | grep -A1 "user" | tail -1 | tr -d ' ')
  [ "$v" = "$u" ] || { echo "ÉCHEC isolation $u (lu: $v)"; FAIL=$((FAIL+1)); }
done
echo "isolation : $((N-FAIL))/$N OK"
echo "résultats détaillés : $LOG"
