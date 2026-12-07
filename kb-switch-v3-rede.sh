#!/bin/bash
# kb-switch.sh (v3: troca coordenada pela rede)
# Rode uma copia em cada MacBook. Quando voce mexe no trackpad de um Mac que
# esta sem o teclado, ele pede ao outro Mac (pela rede local) que libere o
# Magic Keyboard; o outro esquece o teclado e avisa na hora, e este pareia
# enquanto o teclado ainda esta acordado (sem precisar apertar teclas).
# Sem rede (PEER vazio ou outro Mac dormindo), cai no modo antigo (v2).
#
# Requer: brew install blueutil
# Config por Mac em ~/.config/kbswitch.conf (sobrescreve os valores abaixo):
#   PEER="Nome-do-Outro-Mac.local"
#   TOKEN="mesma-senha-nos-dois"

KB="b0-be-83-e5-c2-97"   # endereco do teclado: veja em `blueutil --paired`
PEER=""                  # nome do OUTRO Mac na rede (scutil --get LocalHostName + .local)
PORT=47777               # porta TCP usada entre os dois Macs
TOKEN="troque-isto"      # senha simples para so o outro Mac poder pedir o teclado

POLL=0.5       # segundos entre checagens
GRACE=1        # segundos desconectado antes de esquecer
WAKE_GRACE=10  # logo apos o Mac acordar, espera isso pelo teclado antes de esquecer
IDLE_MAX=10    # so pede/pareia se este Mac recebeu entrada nos ultimos N segundos
RELEASE_IDLE=2 # so libera para o outro Mac se ninguem mexeu NESTE Mac ha N segundos
ASK_EVERY=2    # intervalo minimo entre pedidos ao outro Mac

CONF="$HOME/.config/kbswitch.conf"
[ -f "$CONF" ] && . "$CONF"

# --- localiza o blueutil (o launchd nao herda o PATH do Homebrew) -----------
BU="${BLUEUTIL:-}"
if [ -z "$BU" ]; then
  for p in /opt/homebrew/bin/blueutil /usr/local/bin/blueutil; do
    if [ -x "$p" ]; then BU="$p"; break; fi
  done
fi
if [ -z "$BU" ]; then
  echo "blueutil nao encontrado. Instale com: brew install blueutil"
  exit 1
fi

KB=$(printf '%s' "$KB" | tr 'A-F:' 'a-f-')

STATE="${TMPDIR:-/tmp}/kbswitch"
mkdir -p "$STATE"
rmdir "$STATE/lock" 2>/dev/null
echo 0 > "$STATE/released"

log()       { echo "$(date '+%F %T') $*"; }
notify()    { osascript -e "display notification \"$1\" with title \"Magic Keyboard\"" >/dev/null 2>&1 || true; }
bt_on()     { [ "$("$BU" --power 2>/dev/null)" = "1" ]; }
connected() { [ "$("$BU" --is-connected "$KB" 2>/dev/null)" = "1" ]; }
paired()    { "$BU" --paired 2>/dev/null | grep -q "address: $KB"; }
idle()      { ioreg -c IOHIDSystem | awk '/HIDIdleTime/ {print int($NF/1000000000); exit}'; }
send()      { [ -n "$PEER" ] && printf '%s %s\n' "$TOKEN" "$1" | nc -G 1 -w 1 "$PEER" "$PORT" >/dev/null 2>&1; }

# trava simples para o laco principal e o ouvinte nao mexerem no BT ao mesmo tempo
lock()      { local n=0; until mkdir "$STATE/lock" 2>/dev/null; do sleep 0.1; n=$((n+1)); [ $n -gt 150 ] && return 1; done; }
unlock()    { rmdir "$STATE/lock" 2>/dev/null; }

# esquece o teclado e marca a hora (este Mac so volta a pegar com entrada nova)
forget() {
  "$BU" --unpair "$KB" >/dev/null 2>&1
  if paired; then log "falha ao esquecer o teclado"; return 1; fi
  date +%s > "$STATE/released"
  log "teclado esquecido"
  notify "Teclado liberado"
}

# pareia e conecta; sucesso so se ficou conectado
claim() {
  lock || return 1
  connected && { unlock; return 0; }
  "$BU" --pair "$KB" >/dev/null 2>&1
  "$BU" --connect "$KB" >/dev/null 2>&1
  if connected; then
    log "teclado pareado e conectado"
    notify "Teclado conectado"
    unlock; return 0
  fi
  unlock; return 1
}

# este Mac esta em uso, e houve entrada DEPOIS da ultima vez que liberou?
wants_kb() {
  local i rel now
  i=$(idle); i=${i:-999999}
  rel=$(cat "$STATE/released" 2>/dev/null || echo 0)
  now=$(date +%s)
  [ "$i" -lt "$IDLE_MAX" ] && [ "$i" -lt $((now - rel)) ]
}

# --- ouvinte: atende pedidos do outro Mac -----------------------------------
listen() {
  while true; do
    nc -lk "$PORT" 2>/dev/null | while read -r tok cmd; do
      if [ "$tok" != "$TOKEN" ]; then log "mensagem com TOKEN errado, ignorada"; continue; fi
      case "$cmd" in
        release)
          log "outro Mac pediu o teclado"
          if paired; then
            i=$(idle)
            if [ "${i:-0}" -ge "$RELEASE_IDLE" ]; then
              lock && { forget; unlock; }
              if paired; then log "nao consegui liberar"; else send go || log "falha ao avisar o outro Mac"; fi
            else
              log "recusado: este Mac foi usado ha ${i}s"
            fi
          else
            log "teclado nao esta aqui, liberado"
            send go || log "falha ao avisar o outro Mac"
          fi ;;
        go)
          log "outro Mac liberou o teclado"
          claim || log "pareamento falhou (teclado dormindo? aperte uma tecla)" ;;
      esac
    done
    sleep 1
  done
}

trap 'kill 0' EXIT
if [ -n "$PEER" ]; then
  listen &
  log "iniciado (teclado $KB, outro Mac: $PEER:$PORT)"
else
  log "iniciado (teclado $KB, sem outro Mac configurado: modo v2)"
fi

if connected; then log "estado: teclado conectado aqui"; elif paired; then log "estado: pareado aqui, mas desconectado"; else log "estado: teclado nao esta aqui"; fi

was_connected=0
gone_since=0
last_ask=0
peer_ok=0

while true; do
  before=$(date +%s)
  sleep "$POLL"
  now=$(date +%s)

  if [ $((now - before)) -gt 5 ]; then
    log "Mac acordou"
    was_connected=0
    gone_since=0
  fi

  if connected; then
    was_connected=1
    gone_since=0
    continue
  fi

  if ! bt_on; then
    was_connected=0
    gone_since=0
    continue
  fi

  if paired; then
    [ "$gone_since" -eq 0 ] && gone_since=$now
    waited=$((now - gone_since))

    if [ "$was_connected" = 1 ]; then
      # teclado desligado/sumiu com o Mac acordado: libera rapido
      if [ "$waited" -ge "$GRACE" ]; then
        lock && { forget; unlock; }
        was_connected=0; gone_since=0
      fi
    elif [ "$waited" -ge "$WAKE_GRACE" ]; then
      "$BU" --connect "$KB" >/dev/null 2>&1
      if ! connected; then
        lock && { forget; unlock; }
        gone_since=0
      fi
    fi

  else
    gone_since=0
    wants_kb || continue

    if [ -n "$PEER" ] && [ $((now - last_ask)) -ge "$ASK_EVERY" ]; then
      last_ask=$now
      log "pedindo o teclado ao outro Mac"
      if send release; then peer_ok=1; else peer_ok=0; log "outro Mac nao respondeu ($PEER:$PORT)"; fi
    fi
    # com o outro Mac respondendo, quem pareia e o ouvinte (ao receber "go");
    # se ele nao responde (dormindo, sem rede), tenta direto como na v2
    [ "$peer_ok" = 1 ] || claim
  fi
done
