#!/usr/bin/env python3
"""Aplica a una copia del repositorio de Tao (teorth/optimizationproblems) el cambio de la constante 13b.

Autor: Roberto Blanco Gómez, con su motor matemático SyntheticMind (creado por él). Claude: solo asistente.

Solo toca Markdown, como piden sus normas (CONTRIBUTING.md):
  constants/13b.md   una fila al final de «Known lower bounds», una referencia al final de «References»
                     y una línea al final de «Contribution notes»
  README.md          la mitad con asterisco de la celda 13b y una línea al principio de «Recent progress»
No envía nada: deja la copia modificada para pasar su comprobador (scripts/check_pages.py) y sacar el diff.

Las cifras salen de un JSON (el claims.json que escribe rellena.py, más repositorio, commit y DOI):
  {"tau": "2093/2500", "leaves": 0, "excluded": 0, "min_bound": "0.8372...", "sha_bin": "...", "sha_gz": "...",
   "gz_name": "cert_c3579_08372.bin.gz", "extra": "R" | "RC" | "", "date": "11 Dec 2026",
   "repo": "https://github.com/<cuenta>/<repo>", "commit": "<40 hex>", "doi": "10.5281/zenodo.NNN"}

Uso: propuesta_tao.py CARPETA_DEL_REPOSITORIO DATOS.json
Sale con 1 si no encuentra en las páginas lo que espera (para no escribir a ciegas).
"""
import json
import re
import sys
from fractions import Fraction

CLAVE = "BlancoGomez2026"
URL_13B = "https://teorth.github.io/optimizationproblems/constants/13b.html"


def parada(msg):
    print("PARADA:", msg)
    return 1


def miles(n):
    return "{:,}".format(int(n))


def textos(d):
    tau = Fraction(d["tau"])
    dec = d["tau_dec"]
    excl = int(d["excluded"])
    extra = d.get("extra", "")
    if extra == "RC":
        pasa = ", and the two independent checkers of the [Pinho2026] packet (exact fractions with 128-bit Arb; 256-bit MPFR with GMP rationals)"
    elif extra == "R":
        pasa = ", and the float-free referee checker of the [Pinho2026] packet (exact fractions and 128-bit Arb)"
    else:
        pasa = ""
    arbol = d["repo"] + "/tree/" + d["commit"]
    fila = (
        "| $%s$* | [%s] | Computer assisted, unrefereed ($\\operatorname{area}(\\Omega) > %d/%d$; numerical minimum "
        "$\\approx 0.83730$ for these five bodies, so this family cannot give $0.8373$). The five bodies of [Tom2026] with "
        "[Kir2026]'s reduction, certificate format and verifiers, over the $11$-dimensional translation/rotation box of "
        "[Pinho2026] (translation cut-off $T = 27/128$, arc grid $32$, disc grid $65536$). %s leaves (%s Taylor, %s closed by the translation cut-off; "
        "smallest certified leaf bound $%s$). Passes [Kir2026]'s unmodified `verify_arb.py` (128-bit Arb) and `verify_mpfr` "
        "(160-bit MPFR) at commit `c6c6d4ebd679498c44b696d068f20d947310f642`%s, all on every leaf with $0$ failures; $15$ "
        "negative controls on a calibration certificate of the same family are rejected by all four programs. The search "
        "tries witnesses by levels (the disc and $B\\_3$, then adding $B\\_5$, $B\\_7$, $B\\_9$), so a box settled by a "
        "subfamily is not subdivided in the coordinates of the remaining bodies; this extends to every level the "
        "sub-body witnesses of [Pinho2026]. Certificate `%s` SHA-256 `%s` "
        "([doi:%s](https://doi.org/%s)); search source, logs and controls at commit `%s` of [%s](%s). |"
        % (dec, CLAVE, tau.numerator, tau.denominator, miles(d["leaves"]), miles(d["leaves"] - excl), miles(excl), d["min_bound"], pasa, d["gz_name"], d["sha_gz"],
           d["doi"], d["doi"], d["commit"], d["repo"].replace("https://github.com/", ""), arbol)
    )
    ref = (
        "- [%s] Blanco Gómez, Roberto. **A lower bound of $%s$ for Lebesgue's universal covering problem: certificate and "
        "search** (%s), unrefereed. Uses the five bodies of [Tom2026] with [Kir2026]'s reduction, certificate format and "
        "verifiers, and the parameter box of [Pinho2026]. [Packet](%s) (search source, verifier logs, negative controls, "
        "reproduction commands); certificate archived at [doi:%s](https://doi.org/%s)."
        % (CLAVE, dec, d["date_long"], arbol, d["doi"], d["doi"])
    )
    nota = (
        "The [%s] row was added by its author; prepared with AI assistance, with the search and the verifications run by "
        "the author on his own computer and the references reviewed by him." % CLAVE
    )
    progreso = (
        "- [13b](%s) **improved lower bound (unverified):** $C\\_{13b} > %d/%d = %s$\\* [%s] by Roberto Blanco Gómez, %s "
        "(previously $0.83670$\\* [Pinho2026]): the five bodies of [Tom2026] (disc plus regular Reuleaux $3$-, $5$-, $7$- and "
        "$9$-gons) with [Kir2026]'s reduction and certificate format, %s leaves, accepted on every leaf by [Kir2026]'s two "
        "unmodified verifiers%s; the numerical minimum of the family is $\\approx 0.83730$, so these bodies cannot give "
        "$0.8373$ ([packet](%s), [certificate](https://doi.org/%s))."
        % (URL_13B, tau.numerator, tau.denominator, dec, CLAVE, d["date"], miles(d["leaves"]),
           pasa.replace(", and the", " and the", 1) if pasa else "", arbol, d["doi"])
    )
    return fila, ref, nota, progreso


def cambia_pagina(ruta, fila, ref, nota):
    t = open(ruta, encoding="utf-8").read()
    if "[%s]" % CLAVE in t:
        return None, "la página ya tiene la clave [%s]" % CLAVE
    lineas = t.split("\n")
    try:
        i_low = next(i for i, ln in enumerate(lineas) if ln.strip() == "## Known lower bounds")
        i_add = next(i for i, ln in enumerate(lineas) if ln.startswith("## Additional comments"))
        i_ref = next(i for i, ln in enumerate(lineas) if ln.strip() == "## References")
        i_not = next(i for i, ln in enumerate(lineas) if ln.strip() == "## Contribution notes")
    except StopIteration:
        return None, "no encuentro las secciones esperadas en 13b.md"
    filas = [i for i in range(i_low, i_add) if lineas[i].startswith("|")]
    if not filas or "[Pinho2026]" not in lineas[filas[-1]]:
        return None, "la última fila de cotas inferiores ya no es la de [Pinho2026]: hay que mirar la página antes de tocarla"
    lineas.insert(filas[-1] + 1, fila)
    i_ref += 1
    i_not += 1
    refs = [i for i in range(i_ref, i_not) if lineas[i].startswith("- [")]
    if not refs:
        return None, "no encuentro la lista de referencias"
    lineas.insert(refs[-1] + 1, ref)
    while lineas and lineas[-1].strip() == "":
        lineas.pop()
    lineas += ["", nota, ""]
    return "\n".join(lineas), None


def cambia_readme(ruta, dec, progreso):
    t = open(ruta, encoding="utf-8").read()
    lineas = t.split("\n")
    fila = [i for i, ln in enumerate(lineas) if ln.startswith("| [13b](")]
    if len(fila) != 1:
        return None, "no encuentro (o hay más de una) la fila 13b del README"
    celdas = lineas[fila[0]].split("|")
    if len(celdas) != 6:
        return None, "la fila 13b del README no tiene cuatro columnas"
    m = re.fullmatch(r"\s*([0-9.]+) \(([0-9.]+)\*\)\s*", celdas[3])
    if not m:
        return None, "la celda inferior de 13b ya no tiene la forma «certificada (sin verificar*)»: %r" % celdas[3]
    if not (Fraction(m.group(2)) < Fraction(dec)):
        return None, "la celda ya recoge una cota igual o mejor (%s): no hay nada que proponer" % m.group(2)
    celdas[3] = " %s (%s*) " % (m.group(1), dec)
    lineas[fila[0]] = "|".join(celdas)
    try:
        i_rp = next(i for i, ln in enumerate(lineas) if ln.strip() == "## Recent progress")
    except StopIteration:
        return None, "no encuentro «Recent progress» en el README"
    j = i_rp + 1
    while j < len(lineas) and not lineas[j].startswith("- "):
        j += 1
    if j >= len(lineas):
        return None, "la lista de «Recent progress» está vacía"
    lineas.insert(j, progreso)
    return "\n".join(lineas), (m.group(1), m.group(2))


def principal(argv):
    if len(argv) != 3:
        print(__doc__)
        return 2
    raiz = argv[1].rstrip("/")
    d = json.load(open(argv[2], encoding="utf-8"))
    falta = [k for k in ("tau", "tau_dec", "leaves", "excluded", "min_bound", "sha_gz", "gz_name", "date", "date_long", "repo", "commit", "doi") if k not in d]
    if falta:
        return parada("faltan datos: %s" % ", ".join(falta))
    if Fraction(d["tau"]) != Fraction(d["tau_dec"]):
        return parada("la cota decimal no coincide con la fracción")
    if not (Fraction(d["min_bound"]) > Fraction(d["tau"])):
        return parada("la cota mínima de hoja no supera la cota pedida")
    fila, ref, nota, progreso = textos(d)
    pagina, err = cambia_pagina(raiz + "/constants/13b.md", fila, ref, nota)
    if pagina is None:
        return parada(err)
    readme, antes = cambia_readme(raiz + "/README.md", d["tau_dec"], progreso)
    if readme is None:
        return parada(antes)
    with open(raiz + "/constants/13b.md", "w", encoding="utf-8") as fh:
        fh.write(pagina)
    with open(raiz + "/README.md", "w", encoding="utf-8") as fh:
        fh.write(readme)
    print("celda 13b del README: %s (%s*) -> %s (%s*)" % (antes[0], antes[1], antes[0], d["tau_dec"]))
    print("escritos constants/13b.md y README.md en", raiz)
    return 0


if __name__ == "__main__":
    sys.exit(principal(sys.argv))
