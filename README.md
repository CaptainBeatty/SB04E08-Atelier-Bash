# Atelier Bash – Automatisation de l’administration système

## Contexte

Ce projet a été réalisé dans le cadre d’un atelier Bash visant à automatiser
des tâches courantes d’administration système sur des serveurs Linux.

L’ensemble des scripts a été développé et testé dans une machine virtuelle
fonctionnant sous **Debian 12**, hébergée sur **VirtualBox**.

## Environnement de travail

- Système : Debian GNU/Linux 12
- Virtualisation : VirtualBox
- Shell : Bash
- Droits : scripts exécutés avec les privilèges administrateur lorsque nécessaire

## Outils développés

Les scripts suivants ont été réalisés :

- `backup.sh` : sauvegarde automatisée de répertoires avec rotation
- `monitor.sh` : surveillance des ressources système
- `create-users.sh` : création et suppression d’utilisateurs à partir d’un CSV
- `cleanup.sh` : nettoyage automatique du système avec mode sécurisé
- `check-services.sh` : vérification de l’état des services critiques
- `sysadmin-tools.sh` : menu centralisé regroupant les outils

## Fichiers de configuration

- `users.csv` : fichier CSV d’exemple pour la gestion des utilisateurs
- `services.conf` : liste des services à surveiller

## Assistance

Dans le cadre de cet atelier, l’outil **OpenAI (option Étudier)** a été utilisé
comme support pédagogique pour :
- la compréhension des concepts Bash,
- l’aide à la structuration des scripts,
- la validation des bonnes pratiques.

Les scripts ont été écrits, testés et validés manuellement par l’auteur.
