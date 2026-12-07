#!/bin/bash
# kb-switch.sh (v2.2: sem cooldown, tentativas curtas de pareamento)
# Esquece o Magic Keyboard quando ele some e pareia de novo quando ele
# reaparece e este Mac esta em uso. Rode uma copia em cada MacBook.
#
# Requer: brew install blueutil

KB="b0-be-83-e5-c2-97"   # endereco do teclado: veja em `blueutil --paired`

POLL=0.3       # segundos entre checagens
GRACE=0        # segundos desconectado antes de esquecer (0 = na hora)
WAIT=30        # quanto tempo cada espera por desconexao dura (para detectar sono do Mac)
WAKE_GRACE=10  # logo apos o Mac acordar, espera isso pelo teclado antes de esquecer
PAIR_TIMEOUT=4 # desiste de uma tentativa de pareamento depois de N segundos e tenta de novo
IDLE_MAX=10    # so tenta parear se este Mac recebeu entrada nos ultimos N segundos
               # (use um valor bem alto, ex. 999999, se so um Mac fica ligado por vez)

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

# aceita o endereco com ':' ou '-', maiusculo ou minusculo
KB=$(printf '%s' "$KB" | tr 'A-F:' 'a-f-')

log()       { echo "$(date '+%F %T') $*"; }
notify()    { osascript -e "display notification \"$1\" with title \"Magic Keyboard\"" >/dev/null 2>&1 || true; }
bt_on()     { [ "$("$BU" --power 2>/dev/null)" = "1" ]; }
connected() { [ "$("$BU" --is-connected "$KB" 2>/dev/null)" = "1" ]; }
paired()    { "$BU" --paired 2>/dev/null | grep -q "address: $KB"; }
idle()      { ioreg -c IOHIDSystem | awk '/HIDIdleTime/ {print int($NF/1000000000); exit}'; }

was_connected=0   # o teclado esteve conectado aqui desde que o Mac acordou?
gone_since=0      # desde quando esta pareado mas desconectado (0 = nao esta)
released_at=0     # quando este Mac liberou o teclado pela ultima vez

# esquece o teclado
forget() {
  "$BU" --unpair "$KB" >/dev/null 2>&1
  # o codigo de saida do --unpair nao e confiavel: confere na lista
  if paired; then
    log "falha ao esquecer o teclado"
    return 1
  fi
  log "teclado esquecido"
  notify "Teclado liberado"
  released_at=$(date +%s)
  was_connected=0
  gone_since=0
}

# blueutil >= 2.7 avisa na hora quando o teclado desconecta
if "$BU" --help 2>&1 | grep -q -- '--wait-disconnect'; then HAS_WAIT=1; else HAS_WAIT=0; fi

# tenta parear, mas desiste depois de PAIR_TIMEOUT segundos: uma tentativa
# com o teclado ainda desligado pode travar muito tempo e atrasar a proxima
try_pair() {
  "$BU" --pair "$KB" >/dev/null 2>&1 &
  local pid=$! n=0
  while kill -0 "$pid" 2>/dev/null; do
    sleep 0.2; n=$((n+1))
    if [ "$n" -ge $((PAIR_TIMEOUT * 5)) ]; then
      kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
      return 1
    fi
  done
  wait "$pid"
}

log "iniciado (teclado $KB, blueutil em $BU, aviso instantaneo: $HAS_WAIT)"

while true; do
  before=$(date +%s)
  sleep "$POLL"
  now=$(date +%s)

  # se a espera durou muito mais que POLL, o Mac dormiu nesse meio-tempo
  if [ $((now - before)) -gt 5 ]; then
    log "Mac acordou"
    was_connected=0
    gone_since=0
  fi

  if connected; then
    # teclado em uso aqui: espera ele desconectar (sem ficar perguntando)
    was_connected=1
    gone_since=0
    if [ "$HAS_WAIT" = 1 ]; then
      t0=$(date +%s)
      "$BU" --wait-disconnect "$KB" "$WAIT" >/dev/null 2>&1
      t1=$(date +%s)
      connected && continue                 # so acabou o tempo de espera
      if [ $((t1 - t0)) -gt $((WAIT + 5)) ]; then
        # a espera durou mais do que devia: o Mac dormiu no meio
        log "Mac acordou"
        was_connected=0
        continue
      fi
      log "teclado desconectou"
      # segue direto para a liberacao, sem esperar o proximo POLL
    else
      continue
    fi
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
      # desligado com o Mac acordado: libera rapido e da a vez ao outro Mac
      if [ "$waited" -ge "$GRACE" ]; then
        t=$(date +%s)
        forget && log "(esquecer levou $(( $(date +%s) - t ))s)"
      fi
    elif [ "$waited" -ge "$WAKE_GRACE" ]; then
      # registro que sobrou de antes (Mac dormiu ou o script reiniciou):
      # tenta reconectar uma vez; se nao der, esquece sem cooldown
      "$BU" --connect "$KB" >/dev/null 2>&1
      if ! connected; then
        forget
      fi
    fi

  else
    # esquecido: pareia se este Mac esta em uso, com entrada DEPOIS de ter
    # liberado o teclado (assim ele nao pega de volta sozinho ao desligar)
    gone_since=0
    i=$(idle); i=${i:-999999}
    if [ "$i" -lt "$IDLE_MAX" ] && [ "$i" -lt $((now - released_at)) ]; then
      if try_pair; then
        "$BU" --connect "$KB" >/dev/null 2>&1
        if connected; then
          log "teclado pareado e conectado"
          notify "Teclado conectado"
        fi
      fi
    fi
  fi
done
