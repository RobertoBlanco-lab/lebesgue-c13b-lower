#!/usr/bin/env bash
# Prepara lo que hay que subir, a partir del certificado ya verificado.  NO sube nada.
#
#   bash empaquetar.sh                         sin DOI todavía
#   bash empaquetar.sh 10.5281/zenodo.1234567  con el DOI reservado en Zenodo
#
# Deja dos carpetas:
#   paquete/       lo que va al repositorio de GitHub (todo ficheros pequeños)
#   para_zenodo/   lo que va a Zenodo: el certificado comprimido y el paquete en un zip
# y dos ficheros: PROPUESTA_TAO.md (fila y texto para la tabla de Tao) y ZENODO.md (descripción del registro).
# Cuando el paquete esté en GitHub, para poner su dirección y su commit en la propuesta:
#   REC_REPO=https://github.com/cuenta/repositorio REC_COMMIT=<commit> bash empaquetar.sh <DOI>
#
# Pasos:
#   1. comprobar que los cuatro verificadores han pasado sobre este certificado
#   2. comprimir el certificado y comprobar que al descomprimir sale el mismo
#   3. controles negativos en este ordenador (quince certificados estropeados; los cuatro verificadores deben rechazarlos)
#   4. copiar el buscador, los guiones y los registros
#   5. rellenar los documentos con las cifras de los registros
#   6. huellas SHA-256 del paquete y zip para Zenodo
#
# Autor: Roberto Blanco Gómez, con su motor matemático SyntheticMind (creado por él). Claude: solo asistente.
set -u

NOMBRE="${REC_NOMBRE:-cert_c3579_08372}"
TAUQ="${REC_TAUQ:-2093/2500}"
VER="verificacion"
PUB="publicar"
SAL="paquete"
ZEN="para_zenodo"
DOI=""
PY="python3"
PROCS=4
HUELLA_CERT=""

DIR_K="terceros/kirschenman"
DIR_P="terceros/pinho"
F_ARB="$DIR_K/c13b-lower/verify/verify_arb.py"
F_REF="$DIR_P/c13b/round2/referee/referee_check.py"

parada() {
  echo
  echo "PARADA: $*"
  return 1
}

huella() {
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" 2>/dev/null | awk '{print $1}'
  else
    sha256sum "$1" 2>/dev/null | awk '{print $1}'
  fi
}

lee_argumentos() {
  if [ $# -ge 1 ]; then
    case "$1" in
      10.*/*) DOI="$1" ;;
      *) echo "aviso: \"$1\" no parece un DOI (10.xxxx/...); sigo sin DOI" ;;
    esac
  fi
  return 0
}

# ---------------------------------------------------------------- paso 1
paso_verificado() {
  echo "== paso 1: el certificado está verificado por los cuatro programas"
  local k
  [ -s "$NOMBRE.bin" ] && [ -s "$NOMBRE.hdr.json" ] || { parada "falta el certificado; lanza antes  bash verificar.sh"; return 1; }
  [ -s "$VER/huellas.txt" ] || { parada "falta la verificación; lanza antes  bash verificar.sh"; return 1; }
  HUELLA_CERT="$(huella "$NOMBRE.bin")"
  if [ "$(awk -v n="$NOMBRE.bin" '$2 == n {print $1}' "$VER/huellas.txt")" != "$HUELLA_CERT" ]; then
    parada "el certificado ha cambiado desde la verificación; vuelve a lanzar  bash verificar.sh"
    return 1
  fi
  local dicho=""
  for k in A B R C; do
    if [ -f "$VER/$k.omitido" ] && { [ "$k" = "R" ] || [ "$k" = "C" ]; }; then
      dicho="$dicho $k(omitido)"
      continue
    fi
    if [ "$(cat "$VER/$k.ok" 2>/dev/null)" != "$HUELLA_CERT" ] || ! grep -q "RESULT: PASS" "$VER/$k.log" 2>/dev/null; then
      parada "el verificador $k no ha pasado sobre este certificado; lanza  bash verificar.sh"
      return 1
    fi
    dicho="$dicho $k"
  done
  if [ -f "$VER/entorno.sh" ]; then
    # shellcheck disable=SC1090,SC1091
    . "$VER/entorno.sh"
  fi
  echo "   conforme: dicen PASS sobre $HUELLA_CERT:$dicho"
  return 0
}

# ---------------------------------------------------------------- paso 2
paso_comprime() {
  echo "== paso 2: comprimir el certificado"
  local gz="$ZEN/$NOMBRE.bin.gz" h
  mkdir -p "$ZEN" "$SAL/certificates" || { parada "no puedo crear las carpetas de salida"; return 1; }
  if [ ! -s "$gz" ] || [ "$NOMBRE.bin" -nt "$gz" ]; then
    gzip -9 -n -c "$NOMBRE.bin" > "$gz.parcial" || { parada "no se pudo comprimir (¿queda sitio en el disco?)"; return 1; }
    mv -f "$gz.parcial" "$gz" || return 1
  fi
  h="$(gunzip -c "$gz" | if command -v shasum >/dev/null 2>&1; then shasum -a 256; else sha256sum; fi | awk '{print $1}')"
  if [ "$h" != "$HUELLA_CERT" ]; then
    parada "el fichero comprimido no devuelve el mismo certificado"
    return 1
  fi
  cp -f "$NOMBRE.hdr.json" "$SAL/certificates/" && cp -f "$NOMBRE.hdr.json" "$ZEN/" || return 1
  echo "   $(wc -c < "$gz" | tr -d ' ') bytes; al descomprimir sale el mismo certificado"
  return 0
}

# ---------------------------------------------------------------- paso 3
paso_controles() {
  echo "== paso 3: controles negativos en este ordenador"
  local trabajo="$VER/controles" salida="$VER/negative_controls_c5_083.txt"
  if [ -s "$salida" ] && grep -q "ALL CONTROLS REJECTED BY ALL VERIFIERS: True" "$salida"; then
    echo "   ya pasados: $(grep -c "REJECTED by all" "$salida") controles rechazados por los cuatro"
    return 0
  fi
  mkdir -p "$trabajo" || return 1
  gunzip -c "$PUB/controls/calibration/c5_083.bin.gz" > "$trabajo/c5_083.bin" || { parada "falta el certificado de calibración"; return 1; }
  gunzip -c "$PUB/controls/calibration/c35_08347.bin.gz" > "$trabajo/c35_08347.bin" || { parada "falta el certificado de calibración de tres cuerpos"; return 1; }
  cat > "$trabajo/verificadores.json" <<FIN
{"A_kirschenman_arb": ["$PY", "-I", "$F_ARB", "{hdr}", "{cert}", "--procs", "$PROCS", "--quiet"],
 "B_kirschenman_mpfr": ["$VER/verify_mpfr", "{hdr}", "{cert}", "$PROCS"],
 "C_pinho_packet_mpfr256": ["$VER/verify_indep", "{hdr}", "{cert}", "$PROCS"],
 "R_pinho_packet_referee": ["$PY", "-I", "$F_REF", "{hdr}", "{cert}", "--procs", "$PROCS"]}
FIN
  # el certificado de calibración, sin estropear, tiene que pasar por los cuatro
  "$PY" -I "$F_ARB" "$PUB/controls/calibration/c5_083.hdr.json" "$trabajo/c5_083.bin" --procs "$PROCS" --quiet > "$trabajo/calibracion_A.log" 2>&1 || { parada "el certificado de calibración no pasa el verificador A"; return 1; }
  "$VER/verify_mpfr" "$PUB/controls/calibration/c5_083.hdr.json" "$trabajo/c5_083.bin" "$PROCS" > "$trabajo/calibracion_B.log" 2>&1 || { parada "el certificado de calibración no pasa el verificador B"; return 1; }
  "$PY" -I "$F_REF" "$PUB/controls/calibration/c5_083.hdr.json" "$trabajo/c5_083.bin" --procs "$PROCS" > "$trabajo/calibracion_R.log" 2>&1 || { parada "el certificado de calibración no pasa el comprobador R"; return 1; }
  "$VER/verify_indep" "$PUB/controls/calibration/c5_083.hdr.json" "$trabajo/c5_083.bin" "$PROCS" > "$trabajo/calibracion_C.log" 2>&1 || { parada "el certificado de calibración no pasa el verificador C"; return 1; }
  echo "   el certificado de calibración, sin estropear, pasa por los cuatro"
  "$PY" "$PUB/controls/negative_controls.py" "$PUB/controls/calibration/c5_083.hdr.json" "$trabajo/c5_083.bin" \
      "$PUB/controls/calibration/c35_08347.hdr.json" "$trabajo/c35_08347.bin" "$trabajo/tmp" "$salida.parcial" \
      8373/10000 2093/2500 "$trabajo/verificadores.json" > "$trabajo/controles.log" 2>&1
  if [ $? -ne 0 ] || ! grep -q "ALL CONTROLS REJECTED BY ALL VERIFIERS: True" "$salida.parcial" 2>/dev/null; then
    parada "algún control negativo NO ha sido rechazado (detalle en $trabajo/controles.log)"
    return 1
  fi
  mv -f "$salida.parcial" "$salida" || return 1
  echo "   $(grep -c "REJECTED by all" "$salida") controles, todos rechazados por los cuatro verificadores"
  return 0
}

# ---------------------------------------------------------------- paso 4
copia() {   # origen destino
  cp -f "$1" "$2" || { parada "no puedo copiar $1"; return 1; }
  return 0
}

paso_copia() {
  echo "== paso 4: buscador, guiones y registros"
  local k
  mkdir -p "$SAL/search" "$SAL/controls/calibration" "$SAL/numerics" "$SAL/logs" || { parada "no puedo crear las carpetas del paquete"; return 1; }
  for k in busca_rb.c correr.sh estado.sh verificar.sh preverifica.py empaquetar.sh; do
    copia "$k" "$SAL/search/" || return 1
  done
  copia "$PUB/rellena.py" "$SAL/search/" || return 1
  copia "$PUB/propuesta_tao.py" "$SAL/search/" || return 1
  copia "$PUB/search_README.md" "$SAL/search/README.md" || return 1
  copia "$PUB/controls/negative_controls.py" "$SAL/controls/" || return 1
  copia "$PUB/controls/verifiers.example.json" "$SAL/controls/" || return 1
  sed "s|@CONTROLS_WHERE@|run on $(cat "$VER/maquina.txt" 2>/dev/null)|" "$PUB/controls/README.md" > "$SAL/controls/README.md" || return 1
  copia "$VER/negative_controls_c5_083.txt" "$SAL/controls/" || return 1
  for k in c5_083.bin.gz c5_083.hdr.json c35_08347.bin.gz c35_08347.hdr.json; do
    copia "$PUB/controls/calibration/$k" "$SAL/controls/calibration/" || return 1
  done
  copia "$PUB/numerics/near_optimal_placement_c3579.json" "$SAL/numerics/" || return 1
  copia "$NOMBRE.json" "$SAL/logs/search_summary.json" || return 1
  copia "$VER/estado_final.json" "$SAL/logs/search_status.json" || return 1
  for k in A B R C; do
    if [ -f "$VER/$k.omitido" ]; then
      copia "$VER/$k.omitido" "$SAL/logs/verifier_$k.not_run.txt" || return 1
    else
      copia "$VER/$k.log" "$SAL/logs/verifier_$k.log" || return 1
    fi
  done
  copia "$VER/fuentes.txt" "$SAL/logs/pinned_sources.txt" || return 1
  copia "$VER/huellas.txt" "$SAL/logs/certificate_sha256.txt" || return 1
  copia "$VER/RESUMEN.txt" "$SAL/logs/SUMMARY_es.txt" || return 1
  if [ -s paradas_busqueda.log ]; then
    copia paradas_busqueda.log "$SAL/logs/search_stops.log" || return 1
  fi
  return 0
}

# ---------------------------------------------------------------- paso 5
paso_documentos() {
  echo "== paso 5: documentos con las cifras de los registros"
  if [ -n "$DOI" ]; then
    "$PY" "$PUB/rellena.py" "$NOMBRE" "$TAUQ" "$VER" "$PUB/plantillas" "$SAL" PROPUESTA_TAO.md "$ZEN/$NOMBRE.bin.gz" "$DOI" || return 1
  else
    "$PY" "$PUB/rellena.py" "$NOMBRE" "$TAUQ" "$VER" "$PUB/plantillas" "$SAL" PROPUESTA_TAO.md "$ZEN/$NOMBRE.bin.gz" || return 1
  fi
  if [ "$(wc -c < "$ZEN/$NOMBRE.bin.gz" | tr -d ' ')" -le 99614720 ]; then
    cp -f "$ZEN/$NOMBRE.bin.gz" "$SAL/certificates/" || return 1
  fi
  return 0
}

# ---------------------------------------------------------------- paso 6
paso_huellas() {
  echo "== paso 6: huellas del paquete y zip para Zenodo"
  {
    echo "$(huella "$ZEN/$NOMBRE.bin.gz")  $NOMBRE.bin.gz"
    echo "$HUELLA_CERT  $NOMBRE.bin"
    echo "$(huella "$NOMBRE.hdr.json")  $NOMBRE.hdr.json"
  } > "$SAL/certificates/SHA256SUMS" || { parada "no puedo escribir las huellas del certificado"; return 1; }
  ( cd "$SAL" && find . -type f ! -name "SHA256SUMS*" ! -name ".DS_Store" | LC_ALL=C sort | while IFS= read -r f; do
      if command -v shasum >/dev/null 2>&1; then shasum -a 256 "$f"; else sha256sum "$f"; fi
    done > SHA256SUMS.parcial && mv -f SHA256SUMS.parcial SHA256SUMS ) || { parada "no se pudieron calcular las huellas del paquete"; return 1; }
  echo "   $(wc -l < "$SAL/SHA256SUMS" | tr -d ' ') ficheros en el paquete"
  if command -v zip >/dev/null 2>&1; then
    ( cd "$SAL" && zip -q -r "../$ZEN/paquete.$$.zip" . -x "*.DS_Store" -x "certificates/*.bin.gz" ) || { parada "no se pudo hacer el zip"; return 1; }
    mv -f "$ZEN/paquete.$$.zip" "$ZEN/lebesgue-c13b-0.8372-packet.zip" || return 1
  else
    echo "   aviso: no hay zip en este ordenador; el paquete queda sin comprimir"
  fi
  {
    echo "$(huella "$ZEN/$NOMBRE.bin.gz")  $NOMBRE.bin.gz"
    echo "$(huella "$ZEN/$NOMBRE.hdr.json")  $NOMBRE.hdr.json"
    [ -f "$ZEN/lebesgue-c13b-0.8372-packet.zip" ] && echo "$(huella "$ZEN/lebesgue-c13b-0.8372-packet.zip")  lebesgue-c13b-0.8372-packet.zip"
  } > "$ZEN/SHA256SUMS"
  return 0
}

principal() {
  cd "$(dirname "$0")" || { echo "PARADA: no puedo entrar en la carpeta del guion"; return 1; }
  lee_argumentos "$@"
  paso_verificado || return 1
  paso_comprime || return 1
  paso_controles || return 1
  paso_copia || return 1
  paso_documentos || return 1
  paso_huellas || return 1
  echo
  echo "LISTO PARA REVISAR (no se ha subido nada):"
  echo "  $SAL/           -> repositorio de GitHub"
  echo "  $ZEN/       -> Zenodo"
  echo "  PROPUESTA_TAO.md  -> fila y texto para la tabla de Tao"
  echo "  ZENODO.md         -> título, descripción y datos del registro de Zenodo"
  return 0
}

principal "$@"
