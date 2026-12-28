# AutoEco

Automatically switch macOS Low Power Mode below a battery threshold. Choose whether plugging in should turn it off. Manual changes take priority until the battery level or power source changes.

## Apple Silicon · macOS 27

Run `zsh build.command` with Xcode command line tools installed. The script runs policy tests and signs `.build/AutoEco.app` locally. Move the app to Applications.

**Permission** — Review `authorize.command` before running it as your normal user. It requests admin approval once and creates a persistent sudoers rule. Any program running under your account can then switch Low Power Mode on or off for battery and AC without a password. Note your initial settings with `pmset -g custom` first.

## En français

AutoEco active le mode économie sous le seuil choisi (30 % par défaut). Lancez `zsh build.command` puis déplacez `.build/AutoEco.app` dans Applications.

Pour automatiser les changements, examinez puis lancez `zsh authorize.command` sans sudo. Après validation administrateur, tout programme de votre session pourra modifier ces deux réglages sans mot de passe. Notez vos réglages avant installation. [Retirer la règle et l’application](Désinstallation.md).

## Licence

[MIT](LICENSE) © 2026 fdesgsqes. Vous pouvez utiliser, modifier et redistribuer le code, y compris à des fins commerciales, en conservant la mention de copyright et le texte de la licence. Les composants tiers restent soumis à leurs licences respectives.
