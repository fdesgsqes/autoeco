#!/bin/zsh
set -eu
account=$(id -un)
[[ "$account" =~ ^[a-zA-Z_][a-zA-Z0-9_-]*$ && "$account" != root ]] || exit 1
rule="$account ALL=(root) NOPASSWD: /usr/bin/pmset -b lowpowermode 0, /usr/bin/pmset -b lowpowermode 1, /usr/bin/pmset -c lowpowermode 0, /usr/bin/pmset -c lowpowermode 1"
cmd="set -eu
umask 077
f=/private/etc/sudoers.d/autoeco
test ! -e \$f
tmp=\$(/usr/bin/mktemp /private/etc/sudoers.d/.autoeco.XXXXXX)
trap '/bin/rm -f \"\$tmp\"' EXIT
echo '$rule' > \"\$tmp\"
/usr/sbin/visudo -cf \"\$tmp\"
/bin/chmod 440 \"\$tmp\"
/bin/ln \"\$tmp\" \"\$f\"
if ! /usr/sbin/visudo -c; then /bin/rm \"\$f\"; exit 1; fi"
/usr/bin/osascript -e 'on run argv' -e 'do shell script (item 1 of argv) with administrator privileges with prompt "AutoEco — autoriser les quatre réglages du mode économie d’énergie pour votre compte."' -e 'end run' "$cmd"
