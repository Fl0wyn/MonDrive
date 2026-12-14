<div align="center">
	<img src=".github/MonDrive.svg" width="96"/>
	<h1>MonDrive</h1>
	<img src="https://img.shields.io/badge/version-2.0.0-informational.svg?style=for-the-badge" />
	<img src="https://img.shields.io/badge/statut-stable-success.svg?style=for-the-badge" />
	<br/><br/>
</div>

État de remplissage des disques d'une liste de serveurs Windows et Linux, en une page HTML
autonome : serveurs injoignables, volumes critiques et à surveiller, tri et filtre.

## Prérequis

- Windows Server 2016 ou supérieur (ou Windows 10/11), Windows PowerShell 5.1 ou PowerShell 7
- Un navigateur récent (Edge, Chrome, Firefox) pour lire le rapport
- Serveurs Windows : compte autorisé à interroger WMI/CIM à distance (WinRM, ou DCOM à défaut)
- Serveurs Linux : client OpenSSH de Windows et une clé SSH dédiée (voir plus bas)

## Installation

Dans une console PowerShell **administrateur** :

```powershell
$v = '2.0.0'
$installer = Join-Path $env:TEMP 'MonDrive-install.ps1'
Invoke-WebRequest -UseBasicParsing "https://github.com/Fl0wyn/MonDrive/releases/download/v$v/install.ps1" -OutFile $installer
powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer -Version $v
```

L'installateur :

1. télécharge `MonDrive.zip` depuis la release demandée et **vérifie son empreinte SHA-256**
   (empreinte calculée par GitHub et fichier `MonDrive.zip.sha256` de la release) ; sans empreinte,
   l'installation est refusée ;
2. si les scripts sont signés (Authenticode), exige que toutes les signatures soient valides ;
3. installe dans `%ProgramFiles%\MonDrive`, dossier modifiable uniquement par les Administrateurs et SYSTEM ;
4. crée la liste des serveurs `%ProgramData%\MonDrive\ListMonDrive.txt`, modifiable uniquement par
   les Administrateurs ;
5. crée le raccourci **MonDrive** sur le Bureau public ;
6. supprime la version 1.x (`C:\Exploitation\MonDrive`, `MonDrive.exe`, `tiny.exe`, `plink.exe`).

### Migration depuis la version 1.x

Les serveurs en version 1.x migrent automatiquement à leur prochain lancement de `MonDrive.exe`.
L'ancienne liste `C:\Exploitation\ListMonDrive.txt` est reprise **sans les mots de passe**, puis
supprimée : ces mots de passe étaient stockés en clair dans un fichier lisible par tous les
utilisateurs du serveur. **Changez-les**, puis configurez l'accès par clé SSH décrit ci-dessous.

### Serveur sans accès Internet

Copier `MonDrive.zip` et `install.ps1` de la release, puis, avec l'empreinte indiquée dans `MonDrive.zip.sha256` :

```powershell
.\install.ps1 -PackagePath D:\MonDrive.zip -Sha256 <empreinte>
```

## Configuration

Modifier la liste des serveurs (le Bloc-notes s'ouvre avec élévation) :

```powershell
& "$env:ProgramFiles\MonDrive\MonDrive.ps1" -EditConfig
```

```text
# Serveurs Windows : nom, nom complet ou adresse IP
SRV-FICHIERS
srv-sql.domaine.local

# Serveurs Linux : utilisateur@serveur [port]
mondrive@srv-web
mondrive@192.168.1.20 2222
```

La liste ne contient **aucun mot de passe** : un mot de passe laissé à la suite d'un serveur Linux est
ignoré et signalé dans le rapport (sans être affiché).

### Serveurs Linux : clé SSH

MonDrive utilise `ssh.exe` (OpenSSH) en mode non interactif : authentification par clé uniquement,
empreinte du serveur obligatoirement connue. Sur le poste qui lance MonDrive, avec le compte qui le lance :

1. Installer le client OpenSSH s'il est absent (Windows Server 2019 et supérieur ; pour 2016, voir
   [Win32-OpenSSH](https://github.com/PowerShell/Win32-OpenSSH)) :

   ```powershell
   Add-WindowsCapability -Online -Name OpenSSH.Client~~~~0.0.1.0
   ```

2. Créer une clé dédiée (MonDrive l'utilise automatiquement) :

   ```powershell
   ssh-keygen -t ed25519 -f "$env:USERPROFILE\.ssh\mondrive_ed25519" -C mondrive
   ```

3. Sur chaque serveur Linux, avec un compte dédié non privilégié (pas `root`), autoriser cette clé
   **uniquement pour la commande utilisée par MonDrive**, dans `~/.ssh/authorized_keys` :

   ```text
   restrict,command="LC_ALL=C df -Pk" ssh-ed25519 AAAA...contenu de mondrive_ed25519.pub... mondrive
   ```

   Même volée, la clé ne permet alors que de lire l'occupation des disques.

4. Valider l'empreinte de chaque serveur par une première connexion manuelle, après l'avoir
   vérifiée auprès de l'administrateur du serveur :

   ```powershell
   ssh -i "$env:USERPROFILE\.ssh\mondrive_ed25519" -p 22 mondrive@srv-web
   ```

   Si l'empreinte d'un serveur change, MonDrive refuse la connexion et l'indique dans le rapport.

## Utilisation

Double-cliquer sur **MonDrive** sur le Bureau. Le rapport s'ouvre dans le navigateur ; le bouton
**Imprimer / PDF** permet de l'enregistrer en PDF.

```powershell
& "$env:ProgramFiles\MonDrive\MonDrive.ps1"                          # rapport ouvert dans le navigateur
& "$env:ProgramFiles\MonDrive\MonDrive.ps1" -Pdf -NoOpen             # HTML + PDF (tâche planifiée)
& "$env:ProgramFiles\MonDrive\MonDrive.ps1" -WarningPercent 75 -CriticalPercent 85
& "$env:ProgramFiles\MonDrive\MonDrive.ps1" -Update                  # installe la dernière version vérifiée
```

| Paramètre                             | Effet                                                                                     |
| ------------------------------------- | ----------------------------------------------------------------------------------------- |
| `-ConfigPath`                         | Autre liste de serveurs                                                                    |
| `-IdentityFile`                       | Autre clé SSH (par défaut `%USERPROFILE%\.ssh\mondrive_ed25519` si elle existe)           |
| `-WarningPercent` / `-CriticalPercent` | Seuils de remplissage (80 et 90 % par défaut)                                             |
| `-TimeoutSec`                         | Délai maximal par serveur (20 s par défaut)                                                |
| `-ThrottleLimit`                      | Serveurs interrogés simultanément (16 par défaut)                                          |
| `-OutputDirectory`                    | Dossier des rapports (par défaut `%LOCALAPPDATA%\MonDrive\Rapports`, privé à l'utilisateur) |
| `-Pdf` / `-NoOpen`                    | Produit aussi un PDF / n'ouvre pas le rapport                                              |
| `-NoUpdateCheck`                      | Ne contacte pas GitHub pour signaler une nouvelle version                                  |
| `-Update`                             | Télécharge, vérifie et installe la dernière version (élévation UAC)                       |
| `-EditConfig`                         | Ouvre la liste des serveurs                                                                |

## Sécurité

- **Aucun mot de passe stocké** : serveurs Windows interrogés avec le compte courant (Kerberos/NTLM),
  serveurs Linux par clé SSH restreinte à la commande `df`.
- **Empreinte SSH vérifiée** (`StrictHostKeyChecking=yes`) : pas de connexion à un serveur usurpé.
- **Liste des serveurs protégée** : modifiable uniquement par les Administrateurs ; MonDrive signale
  une liste modifiable par d'autres comptes (un serveur piège pourrait capter des identifiants).
  Si `%ProgramData%\MonDrive` existait déjà sans appartenir aux Administrateurs, l'installateur
  remet ses droits à zéro et met sa liste de côté (`ListMonDrive.txt.a-verifier-…`) au lieu de la reprendre.
- **Entrées validées** : noms de serveur, utilisateurs et ports vérifiés avant d'être passés à
  `ssh.exe` ou à CIM ; aucun shell intermédiaire.
- **Aucun serveur web** : rapport HTML autonome avec une politique CSP stricte (Trusted Types,
  aucune ressource externe).
- **Pas de mise à jour automatique** : MonDrive signale une nouvelle version ; `-Update` l'installe
  après vérification SHA-256. Aucun code n'est exécuté directement depuis la branche `master`.
- L'empreinte SHA-256 garantit l'intégrité du paquet publié dans la release. Pour garantir aussi
  son origine, signer les scripts (`build.ps1 -CertificateThumbprint ...`).

## Désinstallation

```powershell
& "$env:ProgramFiles\MonDrive\install.ps1" -Uninstall
```

La liste des serveurs (`%ProgramData%\MonDrive`) et les rapports (`%LOCALAPPDATA%\MonDrive\Rapports`) sont conservés.

## Développement

Prérequis : Node.js 20+.

```powershell
npm ci
npm run dev        # interface avec les données d'exemple (sample/data.json)
.\build.ps1        # rapport autonome + paquet dist\MonDrive.zip et son empreinte
.\publish.ps1      # release GitHub (demande confirmation)
```

Pour publier une version : mettre à jour `VERSION`, `package.json` et `CHANGELOG.md`, lancer
`build.ps1` puis `publish.ps1`, **puis** fusionner dans `master` (les versions 1.x suivent `master`
et téléchargent l'installateur de la release).

## Ressources

- [Vue.js](https://vuejs.org/) et [Vite](https://vite.dev/)
- [Win32-OpenSSH](https://github.com/PowerShell/Win32-OpenSSH)
