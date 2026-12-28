# Désinstaller AutoEco

1. Ouvrez AutoEco depuis Spotlight ou Applications. Désactivez « Lancer à l’ouverture de session ». Vérifiez que le commutateur reste éteint. Suspendez l’automatisation.
2. Choisissez « Quitter » dans la fenêtre. Fermer la fenêtre seule laisse le programme actif.
3. Pour désactiver le mode économie sur batterie et sur secteur, exécutez ces lignes dans Terminal. Ignorez cette étape pour garder les modes actuels.

```sh
sudo -n /usr/bin/pmset -b lowpowermode 0
sudo -n /usr/bin/pmset -c lowpowermode 0
```

4. Retirez la règle dédiée et les préférences avec les commandes suivantes. Le mot de passe administrateur est demandé par sudo. Vérifiez que visudo confirme la validité de la configuration.

```sh
sudo /bin/rm -f /private/etc/sudoers.d/autoeco
sudo /usr/sbin/visudo -c
defaults delete fr.local.AutoEco
```

5. Dans Finder, placez /Applications/AutoEco.app dans la Corbeille. Dans Aller au dossier, retirez aussi les dossiers suivants s’ils existent.

- ~/Library/Caches/fr.local.AutoEco
- ~/Library/Saved Application State/fr.local.AutoEco.savedState
- ~/Library/Application Support/fr.local.AutoEco

6. Vérifiez dans le Moniteur d’activité qu’AutoEco est absent et dans Réglages Système › Général › Ouverture qu’il ne figure plus parmi les éléments actifs. Aucun démon ni agent distinct n’est installé. Le dossier des sources est indépendant et peut être conservé ou supprimé.
