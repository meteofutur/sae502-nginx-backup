# SAÉ 5.02 — Hébergement Web Dynamique HTTPS, Sauvegarde Incrémentale & PRA

Automatisation complète de bout en bout (Infrastructure as Code) avec **Ansible** et **Docker** : déploiement d'une application web **PHP/MariaDB** derrière **Nginx en HTTPS**, protection active contre le brute-force (**Fail2ban**), **sauvegardes incrémentales horodatées** (`rsync --link-dest` + `mysqldump`), et **restauration à une date choisie** validée sur **conteneur jetable**.

---

## 1. Architecture de l'infrastructure

L'environnement fonctionne sur un réseau bridge Docker isolé **`net_sae`** (`172.25.0.0/24`, passerelle `172.25.0.1`) regroupant **4 conteneurs permanents** basés sur `ubuntu:26.04` (ainsi qu'un **conteneur jetable** créé à la demande pour les tests de reprise) :

| Conteneur | Adresse IP | Ports exposés | Rôle technique |
| :--- | :--- | :--- | :--- |
| **`ansible-ctrl`** | `172.25.0.2` | — | Nœud de contrôle Ansible (`venv` Python), inventaire, playbooks, clés SSH Ed25519 et secrets Vault. |
| **`web01`** | `172.25.0.3` | `8080:80`, `8443:443` | Serveur Web **Nginx HTTPS** (certificat SSL auto-signé, redirection 301) + **PHP-FPM** + client de sauvegarde incrémentale + **Fail2ban**. |
| **`bkp01`** | `172.25.0.4` | — | Serveur de stockage déporté (`/srv/backups/web01/snapshots/`), compte restreint `bkp-user`, purge cron > 7 jours + **Fail2ban**. |
| **`db01`** | `172.25.0.5` | — | Serveur de base de données **MariaDB** (`sae502_db`) alimentant le journal d'exploitation web + **Fail2ban**. |
| **`web-jetable`** *(éphémère)* | `172.25.0.6` | — | Conteneur temporaire créé puis détruit automatiquement par `tests/test_restore_disposable.sh` pour valider une restauration sans risque. |

---

## 2. Arborescence du dépôt

```text
sae502-nginx-backup/
├── .gitignore                                   # Exclusion des clés privées et fichiers temporaires
├── README.md                                    # Documentation générale du projet
├── ansible.cfg                                  # Configuration par défaut d'Ansible
├── inventaire.ini                               # Inventaire des groupes [web], [db], [backup]
├── site.yml                                     # Playbook principal orchestrant les 5 rôles
├── restore.yml                                  # Playbook de restauration à une date choisie (web + BDD)
├── group_vars/
│   └── all/
│       ├── main.yml                             # Variables centralisées (réseau, BDD, HTTPS, rétention)
│       └── vault.yml                            # Secrets chiffrés avec Ansible Vault (AES256)
├── roles/
│   ├── base/
│   │   └── tasks/main.yml                       # Paquets système, compte user-ansible (sudo), durcissement SSH, Fail2ban
│   ├── mariadb/
│   │   └── tasks/main.yml                       # Installation MariaDB, base sae502_db, utilisateur et table journal_events
│   ├── nginx_https/
│   │   ├── tasks/main.yml                       # Nginx, OpenSSL, PHP-FPM, certificat auto-signé, déploiement site
│   │   └── templates/
│   │       ├── index.php.j2                     # Application dynamique PHP connectée à MariaDB
│   │       └── sae502.conf.j2                   # Virtual Host Nginx (redirection 301 HTTP -> HTTPS + FastCGI PHP)
│   ├── backup_srv/
│   │   └── tasks/main.yml                       # Compte bkp-user, dossier snapshots/ et cron de purge (> 7 jours)
│   └── backup_cli/
│       ├── tasks/main.yml                       # Clé SSH dédiée id_bkp, mariadb-client et cron quotidien
│       └── templates/
│           └── backup.sh.j2                     # Script de sauvegarde incrémentale (mysqldump + rsync --link-dest)
└── tests/
    ├── check.sh                                 # Tests bout en bout (HTTP 301, HTTPS 200, BDD, Fail2ban, snapshot)
    └── test_restore_disposable.sh               # Validation automatisée d'une restauration datée sur conteneur jetable
```

---

## 3. Fonctionnalités clés & choix techniques

1. **Application Web 3-tiers (`web01` + `db01`) :**
   - Nginx sert une application PHP dynamique (`index.php`) permettant de consulter, ajouter et supprimer des événements enregistrés en temps réel dans MariaDB (`db01`).
   - Tout trafic HTTP (`80`) est redirigé en `301` vers HTTPS (`443`) avec un certificat SSL auto-signé généré de manière idempotente (`creates`).
2. **Sécurité & Fail2ban adapté aux conteneurs Docker :**
   - Administration via le compte `user-ansible` (clé Ed25519 + `sudo`), accès direct `root` et authentification par mot de passe désactivés.
   - Secrets chiffrés en AES256 avec `ansible-vault` (`group_vars/all/vault.yml`).
   - **Fail2ban** déployé sur `web01`, `db01` et `bkp01` avec surveillance directe de `/var/log/auth.log` (`backend = polling` et `banaction = hostsdeny`) pour protéger SSH sans dépendre de `systemd`.
3. **Sauvegarde incrémentale par liens durs (`rsync --link-dest`) :**
   - Le script `/usr/local/bin/backup_web01.sh` réalise un dump cohérent de MariaDB (`mysqldump --single-transaction`), rassemble les fichiers web et la configuration Nginx, puis synchronise le tout vers `/srv/backups/web01/snapshots/<DATE>/` sur `bkp01` en référençant `--link-dest=/srv/backups/web01/latest`.
   - Les fichiers inchangés pointent vers le snapshot précédent via des **liens durs** (économie d'espace disque tout en conservant une arborescence complète par date).
4. **Restauration à une date choisie & conteneur jetable :**
   - `restore.yml` liste les snapshots disponibles sur `bkp01` et restaure exactement la date passée via `-e "restore_date=YYYY-MM-DD_HH-MM-SS"` ou `-e "restore_date=latest"` (fichiers web, configuration Nginx et base MariaDB).
   - `tests/test_restore_disposable.sh` démarre un conteneur éphémère **`web-jetable`**, y joue la restauration d'une date précise, contrôle le rendu HTTPS puis détruit automatiquement le conteneur.

---

## 4. Guide de déploiement et de démonstration

### Étape 1 — Cloner le dépôt et lancer les 4 conteneurs Docker
```bash
git clone [https://github.com/meteofutur/sae502-nginx-backup.git](https://github.com/meteofutur/sae502-nginx-backup.git)
cd sae502-nginx-backup

docker network create --subnet=172.25.0.0/24 net_sae

docker run -dit --name ansible-ctrl --hostname ansible-ctrl --network net_sae --ip 172.25.0.2 -v "$(pwd)":/root/sae502 ubuntu:26.04 bash
docker run -dit --name web01        --hostname web01        --network net_sae --ip 172.25.0.3 -p 8080:80 -p 8443:443 ubuntu:26.04 bash
docker run -dit --name bkp01        --hostname bkp01        --network net_sae --ip 172.25.0.4 ubuntu:26.04 bash
docker run -dit --name db01         --hostname db01         --network net_sae --ip 172.25.0.5 ubuntu:26.04 bash
```

### Étape 2 — Déployer l'infrastructure complète depuis `ansible-ctrl`
```bash
docker exec -it ansible-ctrl bash
cd /root/sae502

# Déploiement complet (base + Fail2ban, MariaDB, Nginx HTTPS/PHP, Sauvegarde incrémentale)
ansible-playbook site.yml --ask-vault-pass

# Exécution des tests de validation bout en bout
chmod +x tests/*.sh
./tests/check.sh
```

### Étape 3 — Tester la sauvegarde incrémentale et la restauration à une date choisie
```bash
# 1. Créer manuellement un snapshot horodaté (ex: après ajout d'une donnée sur https://localhost:8443)
ssh user-ansible@172.25.0.3 "sudo /usr/local/bin/backup_web01.sh"

# 2. Lister les dates de snapshots disponibles sur bkp01
ssh user-ansible@172.25.0.4 "ls -1 /srv/backups/web01/snapshots"

# 3. Restaurer une date précise (ou "latest") sur web01 + db01
ansible-playbook restore.yml --ask-vault-pass -e "restore_date=YYYY-MM-DD_HH-MM-SS"

# 4. Tester une restauration sans risque dans un conteneur jetable (depuis la machine hôte)
./tests/test_restore_disposable.sh YYYY-MM-DD_HH-MM-SS
```
