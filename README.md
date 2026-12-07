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
launchctl kickstart -k gui/$(id -u)/local.kbswitch
```

## v3: troca coordenada pela rede (EXPERIMENTAL, nao funciona)

> O `kb-switch.sh` voltou a ser a v2. A v3 esta em `kb-switch-v3-rede.sh`, so para referencia:
> esquecer o teclado com ele ligado deixa o teclado preso ao Mac antigo ate ser desligado e ligado.

Em **cada** Mac, crie `~/.config/kbswitch.conf` apontando para o **outro** Mac:

```
mkdir -p ~/.config
scutil --get LocalHostName     # rode no OUTRO Mac para saber o nome dele
cat > ~/.config/kbswitch.conf <<'CONF'
PEER="Nome-do-Outro-Mac.local"
TOKEN="uma-senha-qualquer-igual-nos-dois"
CONF
```

Depois reinstale o script (comandos acima) e reinicie com `launchctl kickstart -k`.
Se o Firewall do macOS estiver ligado, permita conexões de entrada para o `nc`.
Log: `tail -f /tmp/kb-switch.log`. A versão anterior ficou em `kb-switch-v2.sh`.
