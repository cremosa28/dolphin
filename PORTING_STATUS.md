# Slippi iOS — état du portage initial

Date : 2026-12-26. Branche locale : port/ios-integration.
Le projet est un port du logiciel d'émulation open source, pas une distribution du jeu.
Aucune ISO ni aucun identifiant Slippi n'est copié dans ce dépôt.

## Sources
- project-slippi/dolphin : accd20faa0017338654783e5e3421969e8ddf056
- OatmealDome/dolphin-ios : 7cac54161659421ed95c2cd1c0b0746539a4cd38
- Ancêtre commun : aed420c95d7a152363917e4b827d6cc85eacb502 (Dolphin 2506)
- Extension Rust d'origine : 934f373d3cbcbca9ea3ceb68b53bda875c96abfb

## Intégration
- Base Slippi Mainline conservée.
- 49 fichiers initialement en conflit, résolus dans un worktree distinct.
- Les fichiers de configuration des autres jeux et les projets Visual Studio déjà supprimés par Slippi restent supprimés.
- Conservation des paramètres de timing Slippi et ajout des mécanismes de suspension iOS.
- Préparation de la liaison Rust statique avec la fonctionnalité mainline, cibles smartphone ARM64 et simulateur.
- Workflow de validation iOS à déclenchement manuel, sans ROM, compte Slippi ou certificat.

## Vérifié sous Windows
- Version de disque de l'utilisateur : GALE01, révision 02, empreinte MD5 de la version NTSC-U 1.02.
- Script de préparation FFI : syntaxe, idempotence, refus d'un manifeste inattendu.
- Syntaxe YAML et déclenchement manuel du workflow.
- Aucun conflit Git restant avant l'enregistrement de ce jalon.

## Non vérifié
- La fusion et les adaptations n'ont pas encore compilé sur macOS/Xcode.
- Les réglages de liaison, les frameworks Rust nécessaires, les dépendances iOS et les points d'entrée devront être validés au compilateur.
- L'activation éventuelle du JIT et les performances réelles sur iOS 27 ne sont pas validées.
- L'import de compte Slippi par un mécanisme privé dans l'application, les connexions réseau, les synchronisations rollback et les 60 FPS restent à valider.
- Ne pas tester le mode classé tant que la fiabilité et la compatibilité n'ont pas été démontrées en local puis en direct.

## Étape suivante
Lancer `.github/workflows/ios-port-validation.yml` sur un runner macOS autorisé, corriger les erreurs réelles de compilation, puis installer un IPA personnel signé pour les tests. Le workflow n'inclut ni ne téléverse le disque du jeu.
