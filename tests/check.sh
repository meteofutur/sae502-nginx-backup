#!/usr/bin/env bash
set -euo pipefail

echo "=== 1. Test redirection HTTP -> HTTPS (code 301 attendu) ==="
HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" http://172.25.0.3:80)
echo "Code HTTP reçu : ${HTTP_CODE}"
[ "${HTTP_CODE}" -eq 301 ]

echo "=== 2. Test accès HTTPS (code 200 attendu) ==="
HTTPS_CODE=$(curl -sk -o /dev/null -w "%{http_code}" https://172.25.0.3:443)
echo "Code HTTPS reçu : ${HTTPS_CODE}"
[ "${HTTPS_CODE}" -eq 200 ]

echo "=== 3. Vérification du contenu de la page ==="
curl -sk https://172.25.0.3:443 | grep -q "SAÉ 5.02"
echo "Contenu HTML valide."

echo "=== Tous les tests applicatifs sont PASS ==="
