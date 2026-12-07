# kbswitch

```
brew install blueutil
blueutil --paired        # copie o endereço do teclado para KB= no kb-switch.sh

cd ~/Downloads           # ou a pasta onde os arquivos estão
mkdir -p ~/.local/bin ~/Library/LaunchAgents
cp kb-switch.sh ~/.local/bin/
cp local.kbswitch.plist ~/Library/LaunchAgents/
chmod +x ~/.local/bin/kb-switch.sh

# passo do Golden Gate: remover a marca de quarentena
xattr -c ~/.local/bin/kb-switch.sh ~/Library/LaunchAgents/local.kbswitch.plist

launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/local.kbswitch.plist
```

```
cp kb-switch.sh ~/.local/bin/ && chmod +x ~/.local/bin/kb-switch.sh
Launch kickstart -k gui/$(id -u)/local.kbswitch
```
