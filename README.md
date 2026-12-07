# SAÉ 5.02 — Hébergement Web Nginx HTTPS & Sauvegarde automatisée

## 1. Objectif du projet
Ce projet automatise de bout en bout le déploiement d'un serveur web **Nginx sécurisé en HTTPS** (certificat auto-signé + redirection HTTP → HTTPS) couplé à un **serveur de sauvegarde déporté** (`tar.gz` + `rsync` sur SSH, purge automatique après 7 jours) et un playbook de **restauration rapide**.

## 2. Architecture
Infrastructure composée de 3 conteneurs Docker (`ubuntu:26.04`) sur un réseau bridge dédié `net_sae` (`172.25.0.0/24`, passerelle `172.25.0.1`) :

| Conteneur | Adresse IP | Rôle |
| :--- | :--- | :--- |
| `ansible-ctrl` | `172.25.0.2` | Nœud de contrôle Ansible (venv Python, clés SSH Ed25519, Vault) |
| `web01` | `172.25.0.3` | Serveur Nginx HTTPS (ports `8080:80`, `8443:443`) + client de sauvegarde |
| `bkp01` | `172.25.0.4` | Serveur de sauvegarde (`/srv/backups/web01`, compte dédié `bkp-user`, purge > 7j) |

## 3. Structure du dépôt
```text
.
├── ansible.cfg
├── inventaire.ini
├── site.yml              # Playbook principal (4 rôles dans l'ordre)
├── restore.yml           # Playbook de restauration de la dernière archive
├── group_vars/
│   ├── all.yml           # Variables globales (ports, chemins, rétention)
│   └── vault.yml         # Secrets chiffrés via ansible-vault
├── roles/
│   ├── base/             # Préparation système, user-ansible, durcissement SSH
│   ├── nginx_https/      # Nginx, OpenSSL, certificat SSL, vhost Jinja2, site web
│   ├── backup_srv/       # Compte bkp-user, dossier de sauvegarde, cron de purge
│   └── backup_cli/       # Clé SSH vers bkp01, script tar/rsync, cron quotidien
└── tests/
    └── check.sh          # Vérification HTTP/HTTPS et présence des sauvegardes
