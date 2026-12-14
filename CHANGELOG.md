## Change Log

### [2.0.0] - 14/12/2026

Réécriture complète.

- [ **➕** ] Rapport HTML autonome (Vue 3 + TypeScript) : plus de serveur web, plus de `tiny.exe`
- [ **➕** ] Politique de sécurité du contenu (CSP) stricte par empreintes et Trusted Types
- [ **➕** ] Synthèse : serveurs injoignables, volumes critiques et à surveiller
- [ **➕** ] Tableau triable (nom, état, remplissage) et filtrable (recherche, problèmes uniquement)
- [ **➕** ] Seuils configurables (`-WarningPercent`, `-CriticalPercent`), cause précise des échecs
- [ **➕** ] Linux : tous les systèmes de fichiers `/dev/*` (plus seulement ext4)
- [ **➕** ] Mode sombre automatique, mise en page adaptée à l'impression et aux écrans étroits
- [ **➕** ] Paramètres `-Pdf`, `-NoOpen`, `-OutputDirectory`, `-EditConfig`, `-Update`, `-PassThru`
- [ **🔧** ] Interrogation des serveurs en parallèle
- [ **🔧** ] Linux : OpenSSH par clé, empreinte d'hôte vérifiée, au lieu de `plink.exe` avec mot de passe
- [ **🔧** ] Windows : CIM par WinRM, puis DCOM à défaut, avec délai maximal
- [ **🔧** ] Liste des serveurs dans `%ProgramData%\MonDrive` (modifiable par les Administrateurs uniquement)
- [ **🔧** ] Reprise automatique de l'ancienne liste, sans les mots de passe (supprimée ensuite)
- [ **🔧** ] Installation dans `%ProgramFiles%\MonDrive` (ACL restreintes) au lieu de `C:\Exploitation\MonDrive`
- [ **🔧** ] Mises à jour : notification uniquement, installation sur demande (`-Update`) depuis une release vérifiée par SHA-256
- [ **🔧** ] Correction : la mise à jour arrêtait le processus MonIT au lieu de MonDrive
- [ **❌** ] Mots de passe dans `ListMonDrive.txt` (faille : commande injectable et mots de passe lisibles par tous)
- [ **❌** ] Téléchargement automatique du PDF à l'ouverture (remplacé par le bouton « Imprimer / PDF » et `-Pdf`)
- [ **❌** ] Exécutables `MonDrive.exe`, `tiny.exe` et `plink.exe` embarqués

---

### [1.4] - 17/06/2022

- [ **🔧** ] Correction d'un crash de l'application en cas d'hôte non compatible

---

### [1.3] - 14/06/2022

- [ **➕** ] Ajout de la gestion des disques sous Linux

### [1.2] - 13/04/2022

- [ **🔧** ] Suppression des lignes vides dans le fichier TXT

### [1.1] - 08/04/2022

- [ **➕** ] Téléchargement automatique en PDF du résultat
- [ **🔧** ] Correction d'une erreur d'affichage sur un serveur non joignable

### [1.0] - 08/04/2022

- [ **➕** ] first commit
