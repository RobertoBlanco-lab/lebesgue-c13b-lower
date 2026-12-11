#!/usr/bin/env bash
# Une el certificado del récord (cota 0,8372) y lo pasa por cuatro verificadores independientes.
# Ninguno lo hemos escrito nosotros y ninguno se modifica.
#
#   bash verificar.sh          verificación oficial, con 6 procesos (cuando la búsqueda ha terminado)
#   bash verificar.sh 8        lo mismo con 8 procesos
#   bash verificar.sh trozos   comprobación por trozos MIENTRAS sigue la búsqueda (2 procesos); se para con Ctrl-C
#
# La comprobación por trozos pasa cada caja ya calculada por la comprobación de hoja del verificador A.
# Sirve para enterarse de un fallo cuanto antes. No sustituye a la verificación oficial.
#
# Qué descarga, y solo a esta carpeta:
#   - los verificadores de Will Kirschenman y los del paquete de Ricardo Pinho, de sus repositorios
#     públicos de GitHub, en las versiones que cita la tabla de Tao (menos de 5 MB entre los dos);
#   - la biblioteca python-flint, en un entorno propio (venv_verif/), si el Python del ordenador no la tiene;
#   - GMP y MPFR, en un entorno propio (entorno_mpfr/), si el ordenador no las tiene.
# No instala nada fuera de esta carpeta.
#
# Pasos (cada uno deja su registro en verificacion/ y no se repite si ya salió bien):
#   1. comprobar que la búsqueda ha terminado y unir el certificado
#   2. traer los verificadores en sus versiones fijadas y comprobar sus huellas SHA-256
#   3. cabecera exacta (racionales) y huellas del certificado
#   4. preparar Python (python-flint) y compilar los verificadores en C (GMP y MPFR)
#   5. verificador A de Kirschenman (Python, bolas de Arb, 128 bits)
#   6. verificador B de Kirschenman (C, intervalos MPFR, 160 bits)
#   7. comprobador R del paquete de Pinho (racionales exactos y Arb, 128 bits)
#   8. verificador C del paquete de Pinho (C, intervalos MPFR de 256 bits y racionales GMP)
#   9. resumen
# El resultado solo vale si A y B dicen PASS (son los dos verificadores que acepta la tabla de Tao).
# R y C son comprobaciones añadidas: si alguno falla, todo se da por fallido; si alguno no cabe en la
# memoria de este ordenador (pasa con certificados muy grandes), se omite y queda anotado.
#
# Autor: Roberto Blanco Gómez, con su motor matemático SyntheticMind (creado por él). Claude: solo asistente.
set -u

NOMBRE="${REC_NOMBRE:-cert_c3579_08372}"
CARPETA="${REC_CARPETA:-c5_8372}"
TAU="${REC_TAU:-0.8372}"
TAUQ="${REC_TAUQ:-2093/2500}"
TOPL="${REC_TOPL:-15}"
CUERPOS="3,5,7,9"
KG=32
TEXCL=0.2109375
MARGEN=2e-7
VER="verificacion"
CERROJO="${CARPETA}.en_marcha"
CABECERA_TROZOS="${REC_CABECERA:-cabecera_08372.json}"
PROCS=6
MODO="oficial"

URL_K="https://github.com/willk30/optimization-certificates.git"
COMMIT_K="c6c6d4ebd679498c44b696d068f20d947310f642"
URL_P="https://github.com/rpinho/math-certificates.git"
COMMIT_P="af62ceb864979f5f1c84c085c93db925a1eabdc0"
DIR_K="terceros/kirschenman"
DIR_P="terceros/pinho"
F_ARB="$DIR_K/c13b-lower/verify/verify_arb.py"
F_MPFR="$DIR_K/c13b-lower/verify/verify_mpfr.c"
F_HDR="$DIR_K/c13b-lower/search/make_header.py"
F_REF="$DIR_P/c13b/round2/referee/referee_check.py"
F_IND="$DIR_P/c13b/round2/producer/verify_indep.c"
H_ARB="b05ca6e090f9ffee5b87d68666133cb0d843b824577cdc9a18a65bce65dc2828"
H_MPFR="415f6facf5fa5bce68c109f7ecfaa1f1ee76f71c230978bdd7212b5f097fde71"
H_HDR="8ce3ff8ca3e2ce92817d860df0947f1ba996eb73828d61bc06c8925d0c3769a0"
H_REF="af2d16165231c93b148081b289c1ba277b128dd93fd9202a5b9c1cc7bf8c3b44"
H_IND="b7db78f9d88cb4c1f5d687f54febbcbe75b043c62a431aece497847dcb508395"

PY=""
MPFR_INC=""
MPFR_LIB=""
ARQ=""
HUELLA_CERT=""
HIJO=""
NECESITA_GB=0
HAY_GB=0

parada() {
  echo
  echo "PARADA: $*"
  echo "PARADA: $*" >> "$VER/paradas.log" 2>/dev/null
  return 1
}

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

huella() {
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" 2>/dev/null | awk '{print $1}'
  else
    sha256sum "$1" 2>/dev/null | awk '{print $1}'
  fi
}

lee_argumentos() {
  local n
  n="$(nucleos)"
  if [ "${1:-}" = "trozos" ]; then
    MODO="trozos"
    PROCS=2
    shift
  fi
  [ "$PROCS" -le "$n" ] || PROCS="$n"
  if [ $# -ge 1 ]; then
    if es_entero "$1" && [ "$1" -ge 1 ] && [ "$1" -le "$n" ] && [ "$1" -le 64 ]; then
      PROCS="$1"
    else
      echo "aviso: no entiendo \"$*\" como número de procesos (de 1 a $n); sigo con $PROCS"
    fi
  fi
  return 0
}

busqueda_en_marcha() {
  local otro=""
  [ -f "$CERROJO" ] || return 1
  otro="$(cat "$CERROJO" 2>/dev/null)"
  es_entero "$otro" || return 1
  kill -0 "$otro" 2>/dev/null
}

# ---------------------------------------------------------------- paso 1
guarda_estado() {
  if [ -x ./busca_rb ] && [ -d "$CARPETA" ]; then
    ./busca_rb "$CUERPOS" "$KG" "$TAU" "$TEXCL" "$TOPL" 1 "$CARPETA" "$MARGEN" estado > "$VER/estado_final.json" 2>/dev/null
  fi
  return 0
}

paso_union() {
  echo "== paso 1: unir el certificado"
  if [ -s "$NOMBRE.bin" ] && [ -s "$NOMBRE.json" ]; then
    echo "   ya estaba unido: $NOMBRE.bin"
    [ -s "$VER/estado_final.json" ] || guarda_estado
    return 0
  fi
  [ -x ./busca_rb ] || { parada "falta el buscador compilado; lanza primero  bash correr.sh"; return 1; }
  if busqueda_en_marcha; then
    parada "la búsqueda sigue en marcha; espera a que estado.sh diga TERMINADO"
    return 1
  fi
  local estado pend
  estado="$(./busca_rb "$CUERPOS" "$KG" "$TAU" "$TEXCL" "$TOPL" 1 "$CARPETA" "$MARGEN" estado 2>/dev/null)"
  pend="$(printf '%s' "$estado" | sed -n 's/.*"trabajos_pendientes":\([0-9]*\).*/\1/p')"
  if ! es_entero "$pend"; then
    parada "no puedo leer el estado de la búsqueda"
    return 1
  fi
  if [ "$pend" -ne 0 ]; then
    parada "quedan $pend trabajos de la búsqueda; sigue con  bash correr.sh"
    return 1
  fi
  if ! ./busca_rb "$CUERPOS" "$KG" "$TAU" "$TEXCL" "$TOPL" 1 "$CARPETA" "$MARGEN" une "$NOMBRE.bin.parcial" > "$NOMBRE.json.parcial" 2>> "$VER/paradas.log"; then
    parada "el buscador no ha podido unir el certificado (detalle en $VER/paradas.log)"
    return 1
  fi
  mv -f "$NOMBRE.bin.parcial" "$NOMBRE.bin" && mv -f "$NOMBRE.json.parcial" "$NOMBRE.json" || { parada "no puedo dejar el certificado en la carpeta"; return 1; }
  guarda_estado
  echo "   unido: $NOMBRE.bin"
  cat "$NOMBRE.json"
  return 0
}

# ---------------------------------------------------------------- paso 2
trae_repositorio() {   # url commit destino rutas...
  local url="$1" commit="$2" destino="$3"
  shift 3
  if [ -d "$destino/.git" ] && [ "$(git -C "$destino" rev-parse HEAD 2>/dev/null)" = "$commit" ]; then
    return 0
  fi
  command -v git >/dev/null 2>&1 || { parada "falta git (se instala con  xcode-select --install)"; return 1; }
  if [ -e "$destino" ]; then
    mv "$destino" "$destino.apartado.$(date +%s)" || { parada "no puedo apartar la carpeta $destino"; return 1; }
  fi
  mkdir -p "$(dirname "$destino")" || return 1
  echo "   descargando $url (solo los ficheros necesarios)"
  git clone --quiet --filter=blob:none --no-checkout "$url" "$destino" || { parada "no se pudo descargar $url (¿hay conexión?)"; return 1; }
  git -C "$destino" sparse-checkout set --no-cone "$@" || { parada "git no admite la descarga parcial en $destino"; return 1; }
  git -C "$destino" checkout --quiet "$commit" || { parada "no encuentro la versión $commit en $url"; return 1; }
  return 0
}

comprueba_huella() {   # fichero huella_esperada
  local h
  h="$(huella "$1")"
  if [ "$h" != "$2" ]; then
    parada "la huella de $1 no coincide con la de la versión fijada (esperada $2, hallada ${h:-ninguna})"
    return 1
  fi
  echo "   conforme  $2  $1"
  return 0
}

paso_fuentes() {
  echo "== paso 2: verificadores de sus autores, en las versiones fijadas"
  trae_repositorio "$URL_K" "$COMMIT_K" "$DIR_K" /c13b-lower/verify/ /c13b-lower/search/ /c13b-lower/PROOF.md /LICENSE || return 1
  trae_repositorio "$URL_P" "$COMMIT_P" "$DIR_P" /c13b/round2/referee/referee_check.py /c13b/round2/producer/verify_indep.c /LICENSE || return 1
  comprueba_huella "$F_ARB" "$H_ARB" || return 1
  comprueba_huella "$F_MPFR" "$H_MPFR" || return 1
  comprueba_huella "$F_HDR" "$H_HDR" || return 1
  comprueba_huella "$F_REF" "$H_REF" || return 1
  comprueba_huella "$F_IND" "$H_IND" || return 1
  {
    echo "Kirschenman: $URL_K  commit $COMMIT_K"
    echo "  $H_ARB  c13b-lower/verify/verify_arb.py"
    echo "  $H_MPFR  c13b-lower/verify/verify_mpfr.c"
    echo "  $H_HDR  c13b-lower/search/make_header.py"
    echo "Pinho: $URL_P  commit $COMMIT_P"
    echo "  $H_REF  c13b/round2/referee/referee_check.py"
    echo "  $H_IND  c13b/round2/producer/verify_indep.c"
  } > "$VER/fuentes.txt"
  return 0
}

# ---------------------------------------------------------------- paso 3
paso_cabecera() {
  echo "== paso 3: cabecera exacta y huellas del certificado"
  local py="python3"
  command -v python3 >/dev/null 2>&1 || { parada "falta python3"; return 1; }
  if [ ! -s "$NOMBRE.hdr.json" ]; then
    "$py" -I "$F_HDR" "$NOMBRE.json" "$NOMBRE.hdr.json.parcial" "$TAUQ" > /dev/null || { parada "no se pudo escribir la cabecera"; return 1; }
    mv -f "$NOMBRE.hdr.json.parcial" "$NOMBRE.hdr.json" || return 1
  fi
  if ! grep -q "\"tau\": \"$TAUQ\"" "$NOMBRE.hdr.json"; then
    parada "la cabecera no lleva la cota $TAUQ"
    return 1
  fi
  HUELLA_CERT="$(huella "$NOMBRE.bin")"
  [ -n "$HUELLA_CERT" ] || { parada "no puedo calcular la huella del certificado"; return 1; }
  {
    echo "$HUELLA_CERT  $NOMBRE.bin"
    echo "$(huella "$NOMBRE.hdr.json")  $NOMBRE.hdr.json"
  } > "$VER/huellas.txt"
  cat "$VER/huellas.txt" | sed 's/^/   /'
  return 0
}

# ---------------------------------------------------------------- paso 4
prepara_python() {
  if python3 -I -c "import flint" >/dev/null 2>&1; then
    PY="python3"
  else
    if [ ! -x venv_verif/bin/python3 ]; then
      echo "   creando el entorno venv_verif/ con python-flint"
      python3 -m venv venv_verif || { parada "no se pudo crear el entorno de Python (venv_verif)"; return 1; }
    fi
    if ! venv_verif/bin/python3 -I -c "import flint" >/dev/null 2>&1; then
      venv_verif/bin/python3 -m pip install --quiet "python-flint>=0.6" || { parada "no se pudo instalar python-flint (¿hay conexión?)"; return 1; }
    fi
    PY="venv_verif/bin/python3"
  fi
  "$PY" -I -c "import flint, sys; print('   python', sys.version.split()[0], '· python-flint', flint.__version__)" || { parada "python-flint no responde"; return 1; }
  "$PY" -I -c "import flint, sys; print('python', sys.version.split()[0]); print('python-flint', flint.__version__)" > "$VER/python.txt"
  return 0
}

prueba_mpfr() {   # inclusiones bibliotecas arquitectura
  local inc="$1" lib="$2" arq="$3"
  cat > "$VER/prueba_mpfr.c" <<'FIN'
#include <stdio.h>
#include <gmp.h>
#include <mpfr.h>
int main(void){ mpfr_t x; mpfr_init2(x,64); mpfr_set_ui(x,1,MPFR_RNDN); printf("MPFR %s, GMP %s\n", mpfr_get_version(), gmp_version); mpfr_clear(x); return 0; }
FIN
  # shellcheck disable=SC2086
  cc $arq -o "$VER/prueba_mpfr" "$VER/prueba_mpfr.c" $inc $lib >> "$VER/compilacion.log" 2>&1 || return 1
  "$VER/prueba_mpfr" > "$VER/mpfr.txt" 2>> "$VER/compilacion.log" || return 1
  MPFR_INC="$inc"
  MPFR_LIB="$lib"
  ARQ="$arq"
  return 0
}

busca_mpfr() {
  local d
  if [ -n "${MPFR_CFLAGS:-}" ] && [ -n "${MPFR_LIBS:-}" ]; then
    if prueba_mpfr "$MPFR_CFLAGS" "$MPFR_LIBS" ""; then
      echo "   GMP y MPFR: las indicadas a mano · $(cat "$VER/mpfr.txt")"
      return 0
    fi
  fi
  for d in "${MPFR_PREFIX:-}" /opt/homebrew /usr/local "${CONDA_PREFIX:-}" "$(pwd)/entorno_mpfr" /usr; do
    if [ -n "$d" ] && [ -f "$d/include/mpfr.h" ] && [ -f "$d/include/gmp.h" ]; then
      if prueba_mpfr "-I$d/include" "-L$d/lib -Wl,-rpath,$d/lib -lmpfr -lgmp" ""; then
        echo "   GMP y MPFR: $d · $(cat "$VER/mpfr.txt")"
        return 0
      fi
      if [ "$(uname -s)" = "Darwin" ] && prueba_mpfr "-I$d/include" "-L$d/lib -Wl,-rpath,$d/lib -lmpfr -lgmp" "-arch x86_64"; then
        echo "   GMP y MPFR: $d (versión Intel, bajo Rosetta) · $(cat "$VER/mpfr.txt")"
        return 0
      fi
    fi
  done
  return 1
}

prepara_mpfr() {
  if busca_mpfr; then
    return 0
  fi
  if command -v conda >/dev/null 2>&1 && [ ! -d "$(pwd)/entorno_mpfr" ]; then
    echo "   el ordenador no tiene GMP y MPFR a mano: las pongo en entorno_mpfr/ (solo en esta carpeta)"
    conda create -y -q -p "$(pwd)/entorno_mpfr" -c conda-forge gmp mpfr >> "$VER/conda.log" 2>&1 || { parada "conda no pudo instalar GMP y MPFR (detalle en $VER/conda.log)"; return 1; }
    busca_mpfr && return 0
  fi
  parada "faltan GMP y MPFR (o no enlazan con el compilador). Con Homebrew:  brew install mpfr   y vuelve a lanzar  bash verificar.sh"
  return 1
}

compila_c() {   # fuente salida optimizacion
  local fuente="$1" salida="$2" opt="$3"
  if [ -x "$salida" ] && [ ! "$fuente" -nt "$salida" ]; then
    return 0
  fi
  # shellcheck disable=SC2086
  cc $ARQ "$opt" -o "$salida.nuevo" "$fuente" $MPFR_INC $MPFR_LIB -lpthread -lm >> "$VER/compilacion.log" 2>&1 || { parada "no se pudo compilar $fuente (detalle en $VER/compilacion.log)"; return 1; }
  mv -f "$salida.nuevo" "$salida" || return 1
  return 0
}

paso_herramientas() {
  echo "== paso 4: Python con python-flint; compilar los verificadores en C"
  prepara_python || return 1
  prepara_mpfr || return 1
  compila_c "$F_MPFR" "$VER/verify_mpfr" -O2 || return 1
  compila_c "$F_IND" "$VER/verify_indep" -O3 || return 1
  ( cc --version 2>/dev/null | head -1 ) > "$VER/compilador.txt"
  echo "   compilados sin tocar: verify_mpfr.c (Kirschenman) y verify_indep.c (paquete de Pinho)"
  return 0
}

# ---------------------------------------------------------------- pasos 5 a 8
memoria_bytes() {
  local b=""
  if [ -n "${REC_MEMORIA_BYTES:-}" ]; then
    b="$REC_MEMORIA_BYTES"
  elif [ "$(uname -s)" = "Darwin" ]; then
    b="$(sysctl -n hw.memsize 2>/dev/null)"
  else
    b="$(awk '/MemTotal/ {printf "%.0f", $2 * 1024}' /proc/meminfo 2>/dev/null)"
  fi
  case "$b" in ''|*[!0-9]*) b=8589934592 ;; esac
  echo "$b"
}

cabe_en_memoria() {   # clave bytes_por_hoja carga_el_fichero(0/1)  -> 0 si cabe; deja NECESITA_GB y HAY_GB
  local por_hoja="$2" carga="$3" hojas tam mem necesita
  hojas="$(sed -n 's/.*"leaves":\([0-9]*\).*/\1/p' "$NOMBRE.json" | head -1)"
  tam="$(wc -c < "$NOMBRE.bin" | tr -d ' ')"
  mem="$(memoria_bytes)"
  case "$hojas" in ''|*[!0-9]*) hojas=0 ;; esac
  case "$tam" in ''|*[!0-9]*) tam=0 ;; esac
  necesita=$(( hojas * por_hoja + carga * tam ))
  NECESITA_GB=$(( (necesita + 1073741823) / 1073741824 ))
  HAY_GB=$(( mem / 1073741824 ))
  [ $(( necesita * 4 )) -le $(( mem * 3 )) ]
}

omite_verificador() {   # clave titulo
  local clave="$1" titulo="$2"
  echo "== $titulo"
  echo "   OMITIDO: necesitaría unos $NECESITA_GB GB de memoria y este ordenador tiene $HAY_GB GB"
  echo "needs about $NECESITA_GB GB of memory for this certificate; the machine has $HAY_GB GB" > "$VER/$clave.omitido"
  rm -f "$VER/$clave.ok"
  return 0
}

corre_verificador() {   # clave titulo orden...
  local clave="$1" titulo="$2"
  shift 2
  local marca="$VER/$clave.ok" registro="$VER/$clave.log" t0 t1 sal ultima pid vistas total quieto
  echo "== $titulo"
  if [ -f "$marca" ] && [ "$(cat "$marca" 2>/dev/null)" = "$HUELLA_CERT" ] && grep -q "RESULT: PASS" "$registro" 2>/dev/null; then
    echo "   ya pasado sobre este mismo certificado: $(grep "RESULT:" "$registro" | tail -1)"
    return 0
  fi
  rm -f "$marca" "$VER/$clave.omitido"
  t0="$(date +%s)"
  "$@" > "$registro" 2>&1 &
  pid=$!
  HIJO="$pid"
  vistas=0
  quieto=0
  # se va enseñando lo que escribe el verificador; si calla, un aviso cada cinco minutos (tope: dos días)
  while kill -0 "$pid" 2>/dev/null; do
    sleep 5
    total="$(wc -l < "$registro" 2>/dev/null | tr -d ' ')"
    case "$total" in ''|*[!0-9]*) total="$vistas" ;; esac
    if [ "$total" -gt "$vistas" ]; then
      sed -n "$((vistas + 1)),${total}p" "$registro"
      vistas="$total"
      quieto=0
    else
      quieto=$((quieto + 5))
      if [ $((quieto % 300)) -eq 0 ]; then
        echo "   ... sigue trabajando (lleva $(( ($(date +%s) - t0) / 60 )) min)"
      fi
    fi
    if [ $(( $(date +%s) - t0 )) -gt 172800 ]; then
      kill "$pid" 2>/dev/null
      echo "PARADA: el verificador lleva más de dos días; se corta" >> "$VER/paradas.log"
    fi
  done
  wait "$pid"
  sal=$?
  HIJO=""
  total="$(wc -l < "$registro" 2>/dev/null | tr -d ' ')"
  case "$total" in ''|*[!0-9]*) total="$vistas" ;; esac
  if [ "$total" -gt "$vistas" ]; then
    sed -n "$((vistas + 1)),${total}p" "$registro"
  fi
  t1="$(date +%s)"
  ultima="$(grep "RESULT:" "$registro" | tail -1)"
  echo "segundos de reloj: $((t1 - t0))" >> "$registro"
  if [ "$sal" -ne 0 ] || ! printf '%s' "$ultima" | grep -q "RESULT: PASS"; then
    echo
    echo "#############################################################"
    echo "  NO PASA: $titulo"
    echo "  salida $sal · ${ultima:-sin línea de resultado}"
    echo "  registro: $registro"
    echo "#############################################################"
    echo "FALLO $clave: salida $sal · $ultima" >> "$VER/paradas.log"
    return 1
  fi
  echo "$HUELLA_CERT" > "$marca"
  echo "   $ultima   ($((t1 - t0)) s)"
  return 0
}

paso_verificadores() {
  NECESITA_GB=0
  HAY_GB=0
  # memoria aproximada por hoja de cada programa (medida en sus fuentes y en las corridas publicadas)
  if ! cabe_en_memoria A 400 0; then
    parada "el verificador A necesita unos $NECESITA_GB GB de memoria y este ordenador tiene $HAY_GB GB"
    return 1
  fi
  corre_verificador A "paso 5: verificador A de Kirschenman (Arb, 128 bits)" \
    "$PY" -I "$F_ARB" "$NOMBRE.hdr.json" "$NOMBRE.bin" --procs "$PROCS" || return 1
  if ! cabe_en_memoria B 100 1; then
    parada "el verificador B necesita unos $NECESITA_GB GB de memoria y este ordenador tiene $HAY_GB GB"
    return 1
  fi
  corre_verificador B "paso 6: verificador B de Kirschenman (C y MPFR, 160 bits)" \
    "$VER/verify_mpfr" "$NOMBRE.hdr.json" "$NOMBRE.bin" "$PROCS" || return 1
  if cabe_en_memoria R 400 0; then
    corre_verificador R "paso 7: comprobador R del paquete de Pinho (racionales exactos y Arb)" \
      "$PY" -I "$F_REF" "$NOMBRE.hdr.json" "$NOMBRE.bin" --procs "$PROCS" || return 1
  else
    omite_verificador R "paso 7: comprobador R del paquete de Pinho (racionales exactos y Arb)"
  fi
  if cabe_en_memoria C 2700 1; then
    corre_verificador C "paso 8: verificador C del paquete de Pinho (C, MPFR de 256 bits)" \
      "$VER/verify_indep" "$NOMBRE.hdr.json" "$NOMBRE.bin" "$PROCS" || return 1
  else
    omite_verificador C "paso 8: verificador C del paquete de Pinho (C, MPFR de 256 bits)"
  fi
  return 0
}

# ---------------------------------------------------------------- paso 9
describe_maquina() {
  local cpu="" so=""
  if [ "$(uname -s)" = "Darwin" ]; then
    cpu="$(sysctl -n machdep.cpu.brand_string 2>/dev/null)"
    so="macOS $(sw_vers -productVersion 2>/dev/null)"
  else
    cpu="$(grep -m1 'model name' /proc/cpuinfo 2>/dev/null | sed 's/.*: //')"
    so="$(uname -sr)"
  fi
  echo "${cpu:-procesador sin identificar}, $(nucleos) cores, ${so:-$(uname -s)} ($(uname -m))"
}

paso_resumen() {
  echo "== paso 9: resumen"
  local k
  describe_maquina > "$VER/maquina.txt"
  {
    echo "PY=\"$PY\""
    echo "PROCS=\"$PROCS\""
  } > "$VER/entorno.sh"
  {
    echo "Certificado $NOMBRE: cota inferior $TAUQ para la constante de Lebesgue (C_13b)"
    echo "fecha (UTC): $(date -u '+%Y-%m-%d %H:%M')"
    echo "ordenador: $(cat "$VER/maquina.txt") · procesos usados: $PROCS"
    echo
    echo "-- resumen de la búsqueda"
    cat "$NOMBRE.json"
    echo
    echo "-- huellas SHA-256"
    cat "$VER/huellas.txt"
    echo
    echo "-- verificadores (sin modificar)"
    cat "$VER/fuentes.txt"
    echo
    cat "$VER/python.txt" 2>/dev/null
    cat "$VER/compilador.txt" 2>/dev/null
    cat "$VER/mpfr.txt" 2>/dev/null
    echo
    echo "-- resultados"
    for k in A B R C; do
      if [ -f "$VER/$k.omitido" ]; then
        echo "$k: OMITIDO ($(cat "$VER/$k.omitido"))"
      else
        echo "$k: $(grep "RESULT:" "$VER/$k.log" 2>/dev/null | tail -1)   [$(grep "^segundos de reloj" "$VER/$k.log" 2>/dev/null | tail -1)]"
        grep -h "min certified leaf\|leaves checked:\|leaves checked [0-9]" "$VER/$k.log" 2>/dev/null | tail -2 | sed 's/^/     /'
      fi
    done
  } > "$VER/RESUMEN.txt"
  cat "$VER/RESUMEN.txt"
  echo
  k=""
  [ -f "$VER/R.omitido" ] && k="$k R"
  [ -f "$VER/C.omitido" ] && k="$k C"
  if [ -n "$k" ]; then
    echo "A y B DICEN PASS, y los añadidos que caben en memoria también. Omitidos por memoria:$k. Resumen en $VER/RESUMEN.txt"
  else
    echo "LOS CUATRO VERIFICADORES DICEN PASS. Resumen en $VER/RESUMEN.txt"
  fi
  echo "Siguiente paso:  bash empaquetar.sh"
  return 0
}

al_parar() {
  if [ -n "$HIJO" ]; then
    kill "$HIJO" 2>/dev/null
  fi
  echo
  echo "parado a mano. Lo ya comprobado queda anotado y no se repite."
  exit 130
}

# ---------------------------------------------------------------- comprobación por trozos
modo_trozos() {
  echo "== comprobación por trozos mientras sigue la búsqueda (no es la verificación oficial)"
  local vuelta=0
  [ -s "$CABECERA_TROZOS" ] || { parada "falta $CABECERA_TROZOS"; return 1; }
  [ -s preverifica.py ] || { parada "falta preverifica.py"; return 1; }
  paso_fuentes || return 1
  prepara_python || return 1
  # de paso se dejan compilados los verificadores en C, para saber ya si a este ordenador le falta algo
  if prepara_mpfr && compila_c "$F_MPFR" "$VER/verify_mpfr" -O2 && compila_c "$F_IND" "$VER/verify_indep" -O3; then
    echo "   verificadores en C compilados: todo listo para la verificación oficial"
  else
    echo "   AVISO: los verificadores en C no se han podido preparar; hará falta arreglarlo antes de la verificación oficial"
  fi
  # una pasada por los trabajos acabados y sin comprobar; si la búsqueda sigue, espera un minuto y repite
  while [ "$vuelta" -lt 3000 ]; do
    vuelta=$((vuelta + 1))
    "$PY" -I preverifica.py "$CABECERA_TROZOS" "$CARPETA" "$F_ARB" --procs "$PROCS" --topl "$TOPL" &
    HIJO="$!"
    wait "$HIJO"
    if [ $? -ne 0 ]; then
      HIJO=""
      echo
      echo "#############################################################"
      echo "  LA COMPROBACIÓN POR TROZOS HA ENCONTRADO FALLOS (ver arriba)"
      echo "#############################################################"
      echo "FALLO en la comprobación por trozos" >> "$VER/paradas.log"
      return 1
    fi
    HIJO=""
    if ! busqueda_en_marcha; then
      echo "la búsqueda no está en marcha: comprobado todo lo que hay en los paquetes"
      return 0
    fi
    sleep 60
  done
  return 0
}

principal() {
  cd "$(dirname "$0")" || { echo "PARADA: no puedo entrar en la carpeta del guion"; return 1; }
  mkdir -p "$VER" || { echo "PARADA: no puedo crear la carpeta $VER"; return 1; }
  trap al_parar INT TERM HUP
  lee_argumentos "$@"
  if [ "$MODO" = "trozos" ]; then
    modo_trozos
    return $?
  fi
  paso_union || return 1
  paso_fuentes || return 1
  paso_cabecera || return 1
  paso_herramientas || return 1
  paso_verificadores || return 1
  paso_resumen || return 1
  return 0
}

principal "$@"
