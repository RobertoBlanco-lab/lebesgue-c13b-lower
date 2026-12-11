#!/usr/bin/env python3
"""Rellena los documentos del paquete con las cifras de la corrida, leídas de los registros.

Autor: Roberto Blanco Gómez, con su motor matemático SyntheticMind (creado por él). Claude: solo asistente.

Ninguna cifra se escribe a mano: salen del resumen de la búsqueda (<nombre>.json), del estado final
(verificacion/estado_final.json) y de los registros de los cuatro verificadores (verificacion/A.log, B.log,
R.log, C.log).  Antes de escribir nada comprueba que los cuatro dicen PASS sobre ESTE certificado, con el
mismo número de hojas y sin fallos; si algo no cuadra, para y no escribe.

Uso: rellena.py NOMBRE TAUQ VER PLANTILLAS SALIDA PROPUESTA GZ [DOI]
  GZ = ruta del certificado comprimido (para anotar tamaño y huella); DOI opcional de Zenodo.
Variables de entorno opcionales, para la propuesta a la tabla de Tao: REC_REPO (dirección del repositorio de
GitHub), REC_COMMIT (commit fijado, 40 cifras hexadecimales) y REC_ULTIMA_PR (última propuesta revisada).
Escribe además ZENODO.md (texto de la descripción) y datos_propuesta.json junto a PROPUESTA.
"""
import datetime
import hashlib
import json
import os
import re
import sys
from decimal import Decimal, getcontext
from fractions import Fraction

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import propuesta_tao  # noqa: E402  (textos exactos de la fila, la referencia, la nota y la línea de progreso)

getcontext().prec = 40
LIMITE_GITHUB = 95 * 1024 * 1024


def parada(msg):
    print("PARADA:", msg)
    return 1


def lee(ruta):
    with open(ruta, encoding="utf-8", errors="replace") as fh:
        return fh.read()


def huella(ruta):
    h = hashlib.sha256()
    with open(ruta, "rb") as fh:
        while True:
            b = fh.read(1 << 22)
            if not b:
                break
            h.update(b)
    return h.hexdigest()


def miles(n):
    return "{:,}".format(int(n))


def datos_verificador(ver, clave):
    """Devuelve dict(resultado, hojas, fallos, minimo, reloj) leído del registro del verificador."""
    t = lee(os.path.join(ver, clave + ".log"))
    res = [ln for ln in t.splitlines() if "RESULT:" in ln]
    d = dict(resultado=res[-1].strip() if res else "", hojas=None, fallos=None, minimo=None, reloj=None)
    m = re.search(r"leaves checked:? (\d+), failures:? (\d+)", t)
    if m:
        d["hojas"], d["fallos"] = int(m.group(1)), int(m.group(2))
    m = re.search(r"min certified leaf (?:lower )?bound: \[?([0-9.]+)", t)
    if m:
        d["minimo"] = m.group(1)
    m = re.findall(r"^segundos de reloj: (\d+)", t, flags=re.M)
    if m:
        d["reloj"] = int(m[-1])
    return d


def comprueba(nombre, tauq, ver, resumen):
    """Todas las condiciones para dar el certificado por verificado. Devuelve (ok, datos, mensajes)."""
    msgs = []
    huellas = {}
    for ln in lee(os.path.join(ver, "huellas.txt")).splitlines():
        p = ln.split()
        if len(p) == 2:
            huellas[p[1]] = p[0]
    hb = huellas.get(nombre + ".bin")
    hh = huellas.get(nombre + ".hdr.json")
    if not hb or not hh:
        msgs.append("faltan las huellas del certificado")
    hdr = json.loads(lee(nombre + ".hdr.json"))
    if Fraction(hdr["tau"]) != Fraction(tauq):
        msgs.append("la cabecera no lleva la cota %s" % tauq)
    if huella(nombre + ".hdr.json") != hh:
        msgs.append("la cabecera ha cambiado desde la verificación")
    v = {}
    omitidos = {}
    for k in "ABRC":
        om = os.path.join(ver, k + ".omitido")
        if k in "RC" and os.path.exists(om):
            omitidos[k] = lee(om).strip()
            continue
        try:
            v[k] = datos_verificador(ver, k)
        except OSError:
            msgs.append("falta el registro del verificador %s" % k)
            continue
        marca = os.path.join(ver, k + ".ok")
        if not os.path.exists(marca) or lee(marca).strip() != hb:
            msgs.append("el verificador %s no ha pasado sobre este certificado" % k)
        if "PASS" not in v[k]["resultado"]:
            msgs.append("el verificador %s no dice PASS" % k)
        if v[k]["fallos"] != 0:
            msgs.append("el verificador %s da fallos: %s" % (k, v[k]["fallos"]))
        if v[k]["hojas"] != resumen["leaves"]:
            msgs.append("el verificador %s cuenta %s hojas y la búsqueda %s" % (k, v[k]["hojas"], resumen["leaves"]))
        if v[k]["minimo"] is None or Decimal(v[k]["minimo"]) <= Decimal(Fraction(tauq).numerator) / Decimal(Fraction(tauq).denominator):
            msgs.append("la cota mínima del verificador %s no supera %s" % (k, tauq))
    return (not msgs), dict(hb=hb, hh=hh, v=v, hdr=hdr, omitidos=omitidos), msgs


def tabla_niveles(pn, cuerpos, hojas):
    nombres = ["$D$, $B_{%d}$" % cuerpos[0]]
    for n in cuerpos[1:]:
        nombres.append(nombres[-1] + ", $B_{%d}$" % n)
    filas = ["Leaves of this run by the level at which they were closed:", "",
             "| level | bodies allowed in the witnesses | leaves | share |", "|---|---|---|---|"]
    for i, c in enumerate(pn):
        filas.append("| %d | %s | %s | %.1f %% |" % (i + 1, nombres[i], miles(c), 100.0 * c / max(hojas, 1)))
    return "\n".join(filas)


def frase_niveles(pn, cuerpos, hojas):
    if len(pn) < 3 or hojas <= 0:
        return ""
    sin_ultimo = 100.0 * sum(pn[:-1]) / hojas
    sin_dos = 100.0 * sum(pn[:-2]) / hojas
    return ("In this run %.0f %% of the leaves are closed without $B_{%d}$, and %.0f %% without $B_{%d}$ and $B_{%d}$."
            % (sin_ultimo, cuerpos[-1], sin_dos, cuerpos[-2], cuerpos[-1]))


def principal(argv):
    if len(argv) not in (8, 9):
        print(__doc__)
        return 2
    nombre, tauq, ver, plantillas, salida, propuesta, gz = argv[1:8]
    doi = argv[8] if len(argv) == 9 else ""
    try:
        resumen = json.loads(lee(nombre + ".json").strip().splitlines()[-1])
        estado = json.loads(lee(os.path.join(ver, "estado_final.json")))
    except (OSError, ValueError, IndexError) as e:
        return parada("no puedo leer el resumen de la búsqueda o su estado final (%s)" % e)
    try:
        ok, d, msgs = comprueba(nombre, tauq, ver, resumen)
    except (OSError, ValueError, KeyError) as e:
        return parada("no puedo leer los registros de la verificación (%s)" % e)
    if not ok:
        for m in msgs:
            print("  -", m)
        return parada("el certificado no está verificado; no se escribe nada")
    v = d["v"]
    omitidos = d["omitidos"]
    corridos = [k for k in "ABRC" if k in v]
    cuerpos = d["hdr"]["bodies"]
    tau = Fraction(tauq)
    tau_dec = Decimal(tau.numerator) / Decimal(tau.denominator)
    minimo = min(Decimal(v[k]["minimo"]) for k in corridos)
    margen = Decimal(v["A"]["minimo"]) - tau_dec
    tam_gz = os.path.getsize(gz)
    h_gz = huella(gz)
    en_repo = tam_gz <= LIMITE_GITHUB
    nombre_gz = os.path.basename(gz)
    zen = ("Zenodo, DOI [%s](https://doi.org/%s)" % (doi, doi)) if doi else "Zenodo (DOI to be added)"
    if en_repo:
        gz_line = ("Compressed copy `certificates/%s`: %s bytes, SHA-256 `%s`.  Also archived at %s."
                   % (nombre_gz, miles(tam_gz), h_gz, zen))
        gunzip = ("```bash\nmkdir -p work\ngunzip -c certificates/%s > work/cert.bin\nshasum -a 256 work/cert.bin\n```" % nombre_gz)
    else:
        gz_line = ("The compressed certificate `%s` (%s bytes, SHA-256 `%s`) exceeds GitHub's file limit and is archived at %s."
                   % (nombre_gz, miles(tam_gz), h_gz, zen))
        gunzip = ("Download `%s` from %s (SHA-256 `%s`), then\n\n```bash\nmkdir -p work\ngunzip -c %s > work/cert.bin\nshasum -a 256 work/cert.bin\n```"
                  % (nombre_gz, zen, h_gz, nombre_gz))
    pn = estado.get("por_nivel", [])
    py = lee(os.path.join(ver, "python.txt")).splitlines()
    fichas = {
        "CERT_NAME": nombre,
        "NODES": miles(resumen["nodes"]), "LEAVES": miles(resumen["leaves"]),
        "EXCLUDED": miles(resumen["excluded"]), "TAYLOR": miles(resumen["leaves"] - resumen["excluded"]),
        "COMBO": miles(resumen["combo_leaves"]), "MAXDEPTH": str(resumen["maxdepth"]),
        "MIN_SEARCH": "%.12f" % resumen["min_search_bound"],
        "CERT_BYTES": miles(os.path.getsize(nombre + ".bin")),
        "SHA_BIN": d["hb"], "SHA_HDR": d["hh"],
        "MIN_A": v["A"]["minimo"], "MARGIN": "%.4e" % margen,
        "MIN_SHORT": str(minimo.quantize(Decimal("0.0000000001"), rounding="ROUND_FLOOR")),
        "GZ_LINE": gz_line, "GUNZIP_BLOCK": gunzip,
        "MACHINE": lee(os.path.join(ver, "maquina.txt")).strip(),
        "PYTHON": py[0].strip() if py else "python", "FLINT": py[1].strip() if len(py) > 1 else "python-flint",
        "MPFR": lee(os.path.join(ver, "mpfr.txt")).strip(),
        "CC": lee(os.path.join(ver, "compilador.txt")).strip() or "cc",
        "JOBS": miles(estado.get("trabajos_hechos", 0)), "CPU_S": miles(round(estado.get("cpu_s", 0.0))),
        "LEVEL_TABLE": tabla_niveles(pn, cuerpos, resumen["leaves"]),
        "LEVEL_LINE": frase_niveles(pn, cuerpos, resumen["leaves"]),
        "DATE": datetime.datetime.now(datetime.timezone.utc).strftime("%-d %B %Y"),
        "DOI": doi or "(DOI to be added)",
        "SHA_GZ": h_gz, "GZ_BYTES": miles(tam_gz), "GZ_NAME": nombre_gz,
        "TAUQ": tauq, "TAU_DEC": str(tau_dec),
    }
    programas = {
        "A": ("`verify_arb.py`", "Kirschenman", "Arb balls, 128 bits"),
        "B": ("`verify_mpfr.c`", "Kirschenman", "MPFR endpoint intervals, 160 bits"),
        "R": ("`referee_check.py`", "from Pinho's packet", "exact rationals and Arb balls, 128 bits"),
        "C": ("`verify_indep.c`", "from Pinho's packet", "MPFR intervals, 256 bits, and GMP rationals"),
    }
    filas = ["| | program | author | arithmetic | result | wall time |", "|---|---|---|---|---|---|"]
    for k in "ABRC":
        prog, autor, arit = programas[k]
        if k in v:
            reloj = (miles(v[k]["reloj"]) + " s") if v[k]["reloj"] is not None else "n/a"
            filas.append("| %s | %s | %s | %s | PASS | %s |" % (k, prog, autor, arit, reloj))
        else:
            filas.append("| %s | %s | %s | %s | not run on this certificate | |" % (k, prog, autor, arit))
    fichas["VERIF_TABLE"] = "\n".join(filas)
    fichas["NPROG_WORD"] = {2: "two", 3: "three", 4: "four"}[len(corridos)]
    nota = ""
    for k in "RC":
        if k in omitidos:
            nota += ("  %s was not run on the main certificate (it %s); it was run on the calibration certificate of [controls/](controls/)."
                     % (programas[k][0], omitidos[k]))
    fichas["OMITTED_NOTE"] = nota
    if "R" in v and "C" in v:
        fichas["EXTRA_ROW"] = " and by the two independent checkers of the [Pinho2026] packet"
        fichas["EXTRA_PR"] = (" and the two independent checkers of the `[Pinho2026]` packet at commit `af62ceb`\n"
                              "(exact rationals + Arb; 256-bit MPFR + GMP)")
    elif "R" in v:
        fichas["EXTRA_ROW"] = " and by the independent referee checker of the [Pinho2026] packet"
        fichas["EXTRA_PR"] = (" and the independent referee checker of the `[Pinho2026]` packet at commit `af62ceb`\n"
                              "(exact rationals + Arb)")
    elif "C" in v:
        fichas["EXTRA_ROW"] = " and by the independent C verifier of the [Pinho2026] packet"
        fichas["EXTRA_PR"] = (" and the independent C verifier of the `[Pinho2026]` packet at commit `af62ceb`\n"
                              "(256-bit MPFR + GMP)")
    else:
        fichas["EXTRA_ROW"] = ""
        fichas["EXTRA_PR"] = ""
    if "R" in v and "C" in v:
        fichas["EXTRA_ZEN"] = (", and by the two independent checkers of R. Pinho's packet (exact rationals with 128-bit Arb; "
                               "256-bit MPFR with GMP rationals)")
        extra = "RC"
    elif "R" in v:
        fichas["EXTRA_ZEN"] = ", and by the independent referee checker of R. Pinho's packet (exact rationals and 128-bit Arb)"
        extra = "R"
    else:
        fichas["EXTRA_ZEN"] = ""
        extra = ""
    ahora = datetime.datetime.now(datetime.timezone.utc)
    repo = os.environ.get("REC_REPO", "https://github.com/CUENTA/REPOSITORIO").rstrip("/")
    commit = os.environ.get("REC_COMMIT", "COMMIT")
    datos = {
        "tau": tauq, "tau_dec": str(tau_dec), "leaves": resumen["leaves"], "excluded": resumen["excluded"], "min_bound": v["A"]["minimo"],
        "sha_bin": d["hb"], "sha_gz": h_gz, "gz_name": nombre_gz, "extra": extra,
        "date": ahora.strftime("%-d %b %Y"), "date_long": ahora.strftime("%-d %B %Y"),
        "repo": repo, "commit": commit, "doi": doi or "10.5281/zenodo.PENDIENTE",
    }
    fila, referencia, nota_tao, progreso = propuesta_tao.textos(datos)
    fichas.update({"FILA": fila, "REFERENCIA": referencia, "NOTA": nota_tao, "PROGRESO": progreso,
                   "REPO_TREE": repo + "/tree/" + commit, "ULTIMA_PR": os.environ.get("REC_ULTIMA_PR", "NNN")})
    os.makedirs(salida, exist_ok=True)
    pendientes = set()
    destinos = [(f, os.path.join(salida, f)) for f in ("README.md", "METHOD.md", "REPRODUCE.md", "CREDITS.md", "LICENSE")]
    destinos.append(("PROPUESTA_TAO.md", propuesta))
    destinos.append(("ZENODO.md", os.path.join(os.path.dirname(os.path.abspath(propuesta)), "ZENODO.md")))
    with open(os.path.join(os.path.dirname(os.path.abspath(propuesta)), "datos_propuesta.json"), "w", encoding="utf-8") as fh:
        json.dump(datos, fh, indent=1)
    for origen, destino in destinos:
        t = lee(os.path.join(plantillas, origen))
        for k, val in fichas.items():
            t = t.replace("@" + k + "@", val)
        pendientes.update(re.findall(r"@[A-Z_]+@", t))
        with open(destino, "w", encoding="utf-8") as fh:
            fh.write(t)
    if pendientes:
        return parada("han quedado fichas sin rellenar: %s" % ", ".join(sorted(pendientes)))
    with open(os.path.join(salida, "logs", "claims.json") if os.path.isdir(os.path.join(salida, "logs")) else os.path.join(salida, "claims.json"), "w", encoding="utf-8") as fh:
        json.dump({"claim": "C_13b > %s" % tauq, "certificate_sha256": d["hb"], "header_sha256": d["hh"],
                   "compressed_sha256": h_gz, "leaves": resumen["leaves"], "nodes": resumen["nodes"],
                   "min_certified_leaf_bound": {k: v[k]["minimo"] for k in corridos},
                   "wall_seconds": {k: v[k]["reloj"] for k in corridos},
                   "not_run_on_main_certificate": omitidos, "leaves_by_level": pn}, fh, indent=1)
    print("documentos rellenados en %s; propuesta para la tabla en %s" % (salida, propuesta))
    print("certificado comprimido: %s bytes; %s" % (miles(tam_gz), "cabe en el repositorio" if en_repo else "va solo a Zenodo (pasa del tope de GitHub)"))
    return 0


if __name__ == "__main__":
    sys.exit(principal(sys.argv))
