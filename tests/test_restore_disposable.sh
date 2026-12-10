#!/usr/bin/env bash
set -euo pipefail

# Date de snapshot passée en argument (sinon prend la plus ancienne disponible sur bkp01)
CHOSEN_DATE="${1:-}"
DISPOSABLE_NAME="web-jetable"
DISPOSABLE_IP="172.25.0.6"

cleanup() {
  echo "=== Destruction du conteneur jetable ${DISPOSABLE_NAME} ==="
  docker rm -f "${DISPOSABLE_NAME}" >/dev/null 2>&1 || true
}
trap cleanup EXIT

echo "=== 1. Lancement du conteneur jetable ${DISPOSABLE_NAME} (${DISPOSABLE_IP}) ==="
docker rm -f "${DISPOSABLE_NAME}" >/dev/null 2>&1 || true
docker run -dit --name "${DISPOSABLE_NAME}" --hostname "${DISPOSABLE_NAME}" \
  --network net_sae --ip "${DISPOSABLE_IP}" ubuntu:26.04 bash

echo "=== 2. Préparation minimale SSH + Nginx + PHP dans le conteneur jetable ==="
PUB_KEY=$(docker exec ansible-ctrl cat /root/.ssh/id_ed25519.pub)
docker exec "${DISPOSABLE_NAME}" bash -c "
  apt-get update -qq &&
  apt-get install -y -qq sudo openssh-server rsync nginx openssl php-fpm php-mysql >/dev/null &&
  useradd -m -s /bin/bash -G sudo user-ansible &&
  echo 'user-ansible ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/user-ansible &&
  mkdir -p /home/user-ansible/.ssh /var/www/sae502 /etc/ssl/private &&
  echo '${PUB_KEY}' > /home/user-ansible/.ssh/authorized_keys &&
  chown -R user-ansible:user-ansible /home/user-ansible/.ssh &&
  chmod 700 /home/user-ansible/.ssh && chmod 600 /home/user-ansible/.ssh/authorized_keys &&
  openssl req -x509 -nodes -days 1 -newkey rsa:2048 \
    -keyout /etc/ssl/private/sae502.key -out /etc/ssl/certs/sae502.crt \
    -subj '/CN=web-jetable' >/dev/null 2>&1 &&
  ln -sf /etc/nginx/sites-available/sae502.conf /etc/nginx/sites-enabled/sae502.conf &&
  rm -f /etc/nginx/sites-enabled/default &&
  service ssh start
"

if [ -z "${CHOSEN_DATE}" ]; then
  CHOSEN_DATE=$(docker exec ansible-ctrl ssh -o StrictHostKeyChecking=no user-ansible@172.25.0.4 \
    "ls -1 /srv/backups/web01/snapshots | head -n 1")
fi
echo "=== 3. Exécution de restore.yml sur ${DISPOSABLE_NAME} pour la date : ${CHOSEN_DATE} ==="
docker exec ansible-ctrl bash -c "
  cd /root/sae502 &&
  ansible-playbook restore.yml -e 'target_web=${DISPOSABLE_NAME} restore_date=${CHOSEN_DATE} restore_db=false'
"

echo "=== 4. Vérification HTTP/HTTPS du snapshot restauré dans le conteneur jetable ==="
CODE=$(docker exec ansible-ctrl curl -sk -o /dev/null -w "%{http_code}" "https://${DISPOSABLE_IP}:443")
echo "Code HTTPS sur conteneur jetable : ${CODE}"
[ "${CODE}" -eq 200 ]
docker exec ansible-ctrl curl -sk "https://${DISPOSABLE_IP}:443" | grep -q "SAÉ 5.02"

echo "=== SUCCÈS : Restauration à la date ${CHOSEN_DATE} validée sur conteneur jetable ==="
