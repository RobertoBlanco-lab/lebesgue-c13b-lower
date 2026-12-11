#!/usr/bin/env bash
# Avance del cálculo del récord (cota 0,8372).   Uso:  bash estado.sh
# Cuando diga TERMINADO ya se puede unir y verificar el certificado:  bash verificar.sh
# Autor: Roberto Blanco Gómez, con su motor matemático SyntheticMind (creado por él). Claude: solo asistente.
set -u

CARPETA="c5_8372"
CERROJO="c5_8372.en_marcha"
PARADAS="paradas_busqueda.log"

en_marcha() {
  local otro=""
  [ -f "$CERROJO" ] || return 1
  otro="$(cat "$CERROJO" 2>/dev/null)"
  case "$otro" in ''|*[!0-9]*) return 1 ;; esac
  kill -0 "$otro" 2>/dev/null
}

principal() {
  cd "$(dirname "$0")" || { echo "PARADA: no puedo entrar en la carpeta del guion"; return 1; }
  if [ ! -x ./busca_rb ]; then
    echo "todavía no está compilado: lanza primero  bash correr.sh"
    return 1
  fi
  local salida marcha paradas
  salida="$(./busca_rb 3,5,7,9 32 0.8372 0.2109375 15 1 "$CARPETA" 2e-7 estado 2>/dev/null)"
  if [ -z "$salida" ]; then
    echo "PARADA: el buscador no ha devuelto el estado"
    return 1
  fi
  marcha=0; en_marcha && marcha=1
  paradas=0
  if [ -f "$PARADAS" ]; then paradas="$(grep -c PARADA "$PARADAS" 2>/dev/null)"; fi
  case "$paradas" in ''|*[!0-9]*) paradas=0 ;; esac
  if ! command -v python3 >/dev/null 2>&1; then
    echo "$salida"
    return 0
  fi
  printf '%s' "$salida" | MARCHA="$marcha" NPARADAS="$paradas" python3 -c '
import json, os, sys
try:
    r = json.loads(sys.stdin.read())
except Exception as e:
    print("PARADA: no entiendo el estado del buscador:", e); sys.exit(1)
hojas = r.get("hojas", 0); pend = r.get("trabajos_pendientes", -1)
print("volumen del dominio cerrado: %.2f %%" % (100 * r.get("volumen_hecho", 0.0)))
print("cajas (hojas): %d   trabajos hechos: %d   pendientes: %d" % (hojas, r.get("trabajos_hechos", 0), pend))
if hojas > 0:
    print("cota mínima de las cajas cerradas: %.10f   (hace falta más de 0,8372)" % r.get("min_cota", 0.0))
    print("tiempo de procesador gastado: %.0f s" % r.get("cpu_s", 0.0))
else:
    print("todavía no hay ninguna caja cerrada")
if int(os.environ.get("NPARADAS", "0")) > 0:
    print("avisos del buscador (paradas_busqueda.log): %s" % os.environ["NPARADAS"])
if pend == 0:
    print("TERMINADO: ya se puede unir y verificar el certificado con  bash verificar.sh")
elif os.environ.get("MARCHA") == "1":
    print("EN MARCHA: sigue calculando")
else:
    print("PARADO: para seguir,  bash correr.sh")
' || echo "$salida"
  return 0
}

principal "$@"
