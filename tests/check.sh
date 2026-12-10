#!/usr/bin/env bash
set -euo pipefail

echo "=== 1. Test redirection HTTP -> HTTPS (code 301 attendu) ==="
HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" http://172.25.0.3:80)
echo "Code HTTP reçu : ${HTTP_CODE}"
[ "${HTTP_CODE}" -eq 301 ]

echo "=== 2. Test accès HTTPS et connexion MariaDB (code 200 attendu) ==="
HTTPS_CODE=$(curl -sk -o /dev/null -w "%{http_code}" https://172.25.0.3:443)
echo "Code HTTPS reçu : ${HTTPS_CODE}"
[ "${HTTPS_CODE}" -eq 200 ]
curl -sk https://172.25.0.3:443 | grep -q "Déploiement initial SAÉ 5.02"
echo "Site dynamique PHP + MariaDB opérationnel."

echo "=== 3. Vérification de Fail2ban sur web01 ==="
ssh -o StrictHostKeyChecking=no user-ansible@172.25.0.3 "sudo fail2ban-client status sshd" | grep -q "sshd"
echo "Jail SSH Fail2ban actif."

echo "=== 4. Déclenchement d'une sauvegarde incrémentale test ==="
SNAP_TEST="test_$(date +%Y-%m-%d_%H-%M-%S)"
ssh -o StrictHostKeyChecking=no user-ansible@172.25.0.3 "sudo /usr/local/bin/backup_web01.sh ${SNAP_TEST}"

echo "=== 5. Contrôle du snapshot et du dump SQL sur bkp01 ==="
ssh -o StrictHostKeyChecking=no user-ansible@172.25.0.4 \
  "sudo test -f /srv/backups/web01/snapshots/${SNAP_TEST}/db/sae502_db.sql && sudo test -L /srv/backups/web01/latest"
echo "Snapshot incrémental et dump SQL vérifiés sur bkp01."

echo "=== TOUS LES TESTS SONT PASS ==="
