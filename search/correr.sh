#!/usr/bin/env bash
# Cálculo del récord (cota 0,8372) en el ordenador de Roberto.
# Se puede parar con Ctrl-C y volver a lanzar: lo ya hecho queda guardado en c5_8372/.
#
#   bash correr.sh            trabaja hasta acabar (6 horas como mucho) con 6 hilos
#   bash correr.sh 3600 8     trabaja 3600 segundos con 8 hilos
#
# Si lo que viene detrás no son números (por ejemplo, un comentario pegado con la orden), se ignora
# y se usan los valores normales.
#
# Autor: Roberto Blanco Gómez, con su motor matemático SyntheticMind (creado por él). Claude: solo asistente.
set -u

CARPETA="c5_8372"
CERROJO="c5_8372.en_marcha"
PARADAS="paradas_busqueda.log"
SEG=21600
HILOS=6

es_entero() {
  case "${1:-}" in
    ''|*[!0-9]*) return 1 ;;
    *) [ "${#1}" -le 6 ] ;;
  esac
}

nucleos() {
  local n
  n="$(sysctl -n hw.ncpu 2>/dev/null || nproc 2>/dev/null || echo 4)"
  es_entero "$n" || n=4
  [ "$n" -ge 1 ] || n=1
  echo "$n"
}

lee_argumentos() {
  local n
  n="$(nucleos)"
  [ "$HILOS" -le "$n" ] || HILOS="$n"
  if [ $# -ge 1 ]; then
    if es_entero "$1" && [ "$1" -ge 30 ] && [ "$1" -le 86400 ]; then
      SEG="$1"
    else
      echo "aviso: no entiendo \"$*\" como segundos e hilos; sigo con los valores normales ($SEG s, $HILOS hilos)"
      return 0
    fi
  fi
  if [ $# -ge 2 ]; then
    if es_entero "$2" && [ "$2" -ge 1 ] && [ "$2" -le "$n" ] && [ "$2" -le 128 ]; then
      HILOS="$2"
    else
      echo "aviso: \"$2\" no vale como número de hilos (de 1 a $n); sigo con $HILOS"
    fi
  fi
  return 0
}

compila() {
  if [ -x ./busca_rb ] && [ ! busca_rb.c -nt busca_rb ]; then
    return 0
  fi
  echo "compilando busca_rb..."
  if ! cc -O3 -o busca_rb.nuevo busca_rb.c -lm -lpthread; then
    echo "PARADA: no se pudo compilar. Si falta el compilador:  xcode-select --install"
    return 1
  fi
  mv -f busca_rb.nuevo busca_rb || { echo "PARADA: no puedo dejar el programa compilado en la carpeta"; return 1; }
  return 0
}

toma_cerrojo() {
  local otro=""
  if [ -f "$CERROJO" ]; then
    otro="$(cat "$CERROJO" 2>/dev/null)"
    if es_entero "$otro" && kill -0 "$otro" 2>/dev/null && ps -p "$otro" -o command= 2>/dev/null | grep -q "correr.sh"; then
      echo "PARADA: ya hay un cálculo en marcha en esta carpeta (proceso $otro)."
      echo "        Para ver el avance:  bash estado.sh"
      return 1
    fi
  fi
  echo "$$" > "$CERROJO" || { echo "PARADA: no puedo escribir en la carpeta"; return 1; }
  return 0
}

suelta_cerrojo() {
  if [ -f "$CERROJO" ] && [ "$(cat "$CERROJO" 2>/dev/null)" = "$$" ]; then
    rm -f "$CERROJO"
  fi
  return 0
}

al_parar() {
  echo
  echo "parado a mano: lo hecho queda guardado. Para seguir:  bash correr.sh"
  exit 130
}

principal() {
  cd "$(dirname "$0")" || { echo "PARADA: no puedo entrar en la carpeta del guion"; return 1; }
  [ -f busca_rb.c ] || { echo "PARADA: falta busca_rb.c en $(pwd)"; return 1; }
  lee_argumentos "$@"
  compila || return 1
  mkdir -p "$CARPETA" || { echo "PARADA: no puedo crear la carpeta $CARPETA"; return 1; }
  toma_cerrojo || return 1
  trap suelta_cerrojo EXIT
  trap al_parar INT TERM HUP
  echo "trabajando con $HILOS hilos (tope: $SEG s). Se para con Ctrl-C y se retoma con la misma orden."
  echo "para ver el avance, en otra ventana:  bash estado.sh"
  RB_SUELO=0.05 RB_PHI=3 RB_TOPE_NODOS=4000 ./busca_rb 3,5,7,9 32 0.8372 0.2109375 15 "$HILOS" "$CARPETA" 2e-7 trabaja "$SEG" "$RANDOM" 2>> "$PARADAS"
  local sal=$?
  if [ "$sal" -ne 0 ]; then
    echo "aviso: el buscador terminó con código $sal (detalle en $PARADAS)"
  fi
  suelta_cerrojo
  bash ./estado.sh
  return 0
}

principal "$@"
