#!/usr/bin/env python3
"""Comprobación rigurosa POR TROZOS, mientras la búsqueda sigue en marcha.

Autor: Roberto Blanco Gómez, con su motor matemático SyntheticMind (creado por él). Claude: solo asistente.

Idea de Roberto (11 dic 2026): no esperar al final para saber si el certificado pasa; ir comprobando los
trozos ya acabados a la vez que se calcula el resto.

Qué hace: lee los paquetes de trabajos acabados (paq_*.dat) y pasa cada hoja por la comprobación de hoja del
verificador A de Kirschenman (check_leaf y check_excl de verify_arb.py, cargado tal cual de su fichero, sin
modificar): aritmética de bolas de Arb con 128 bits, la misma que usará la pasada oficial.  Cada trabajo es
una caja conocida del dominio (la da su índice), así que sus hojas se pueden comprobar sin tener todavía el
árbol entero.

Qué NO es: la verificación oficial.  Esa se hace al final, con los verificadores enteros y sin tocar, sobre
el certificado completo (verificar.sh).  Esto sirve para enterarse cuanto antes de un fallo y para llegar a
la pasada oficial sabiendo que va a salir bien.

Lleva la cuenta en <carpeta>.preverificado.tsv: se puede parar y relanzar, y no repite trabajos.

Uso:
  preverifica.py CABECERA.json CARPETA_PAQUETES RUTA_verify_arb.py [--procs N] [--cada K] [--max-seg S]
                 [--topl 15] [--tabla FICHERO.tsv]
    --cada K     comprueba uno de cada K trabajos (muestra repartida por todo el dominio); por defecto todos
    --max-seg S  para al cabo de S segundos (lo hecho queda anotado)
Sale con 0 si no hay ningún fallo entre lo comprobado, con 1 si hay alguno.
"""
import glob
import importlib.util
import json
import os
import struct
import sys
import time
from multiprocessing import Pool

FMT = "<iiqq4q7qdi4xd"
TAM = struct.calcsize(FMT)
NTOP = 5
MAX_TRABAJOS = 5_000_000
V = None          # módulo verify_arb en cada proceso
NPAR = 0


def carga_verificador(ruta, cabecera):
    """Carga verify_arb.py por su ruta y prepara sus tablas con la cabecera dada."""
    global V, NPAR
    esp = importlib.util.spec_from_file_location("verify_arb_kirschenman", ruta)
    mod = importlib.util.module_from_spec(esp)
    esp.loader.exec_module(mod)
    mod.setup(cabecera)
    V = mod
    NPAR = mod.G['NP']
    return mod


def caja_de_trabajo(esc, j, topl):
    """Caja del trabajo (escalón, índice) como lista de (índice, nivel) por coordenada, igual que los verificadores."""
    cortes = topl + 5 * esc
    idx = [0] * NPAR
    niv = [0] * NPAR
    for l in range(cortes):
        k = l % NTOP
        idx[k] = 2 * idx[k] + ((j >> l) & 1)
        niv[k] += 1
    return tuple((idx[k], niv[k]) for k in range(NPAR))


def hojas_del_subarbol(buf, il0):
    """Recorre el subárbol de un trabajo.  Devuelve la lista (tipo, posición, caja).  Lanza ValueError si está mal formado."""
    pos = 0
    hojas = []
    pila = [il0]
    while pila:
        il = pila.pop()
        if pos >= len(buf):
            raise ValueError("subárbol truncado")
        t = buf[pos]
        pos += 1
        if t < NPAR:
            i, l = il[t]
            pila.append(il[:t] + ((2 * i + 1, l + 1),) + il[t + 1:])
            pila.append(il[:t] + ((2 * i, l + 1),) + il[t + 1:])
        elif t == 254:
            hojas.append(('E', pos, il))
        elif t == 255:
            hojas.append(('L', pos, il))
            _, pos = V.parse_payload(buf, pos)
        else:
            raise ValueError("octeto de nodo no válido %d en %d" % (t, pos - 1))
    if pos != len(buf):
        raise ValueError("sobran octetos tras el subárbol")
    return hojas


def inicia(ruta_verificador, cabecera):
    carga_verificador(ruta_verificador, cabecera)


def comprueba_trabajo(tarea):
    """tarea = (escalón, índice, fichero, desplazamiento, octetos, hojas_anotadas, topl).
    Devuelve (escalón, índice, hojas, fallos, cota mínima, primer fallo, segundos)."""
    esc, j, fichero, despl, nbytes, hojas_anot, topl = tarea
    t0 = time.time()
    try:
        with open(fichero, "rb") as fh:
            fh.seek(despl)
            buf = fh.read(nbytes)
        if len(buf) != nbytes:
            return (esc, j, 0, 1, None, "registro incompleto en el paquete", time.time() - t0)
        hojas = hojas_del_subarbol(buf, caja_de_trabajo(esc, j, topl))
    except (OSError, ValueError, struct.error) as e:
        return (esc, j, 0, 1, None, "subárbol ilegible: %s" % e, time.time() - t0)
    fallos = 0
    primero = None
    minimo = None
    for tipo, pos, il in hojas:
        if tipo == 'E':
            if not V.check_excl(il):
                fallos += 1
                primero = primero or "hoja excluida que no lo está, en %d" % pos
            continue
        try:
            ok, por_que, cota = V.check_leaf(buf, pos, il)
        except Exception as e:                     # cualquier tropiezo del comprobador cuenta como fallo
            ok, por_que, cota = False, "excepción: %s" % e, None
        if not ok:
            fallos += 1
            primero = primero or "%s, en %d" % (por_que, pos)
        else:
            lo = float(cota.lower().mid())
            if minimo is None or lo < minimo:
                minimo = lo
    if len(hojas) != hojas_anot:
        fallos += 1
        primero = primero or "el paquete anota %d hojas y el subárbol tiene %d" % (hojas_anot, len(hojas))
    return (esc, j, len(hojas), fallos, minimo, primero, time.time() - t0)


def lee_paquetes(carpeta):
    """Trabajos acabados: {(esc, j): (fichero, desplazamiento, octetos, hojas)}.  Solo registros completos."""
    hechos = {}
    for f in sorted(glob.glob(os.path.join(carpeta, "paq_*.dat"))):
        try:
            tam_fichero = os.path.getsize(f)
            with open(f, "rb") as fh:
                while len(hechos) < MAX_TRABAJOS:
                    cab = fh.read(TAM)
                    if len(cab) < TAM:
                        break
                    r = struct.unpack(FMT, cab)
                    esc, j, nb = r[0], r[2], r[3]
                    if nb == -1:
                        continue
                    if nb < 0 or esc < 0 or esc > 2:
                        break
                    despl = fh.tell()
                    if despl + nb > tam_fichero:
                        break
                    fh.seek(nb, 1)
                    hechos.setdefault((esc, j), (f, despl, nb, r[4]))
        except OSError:
            continue
    return hechos


def lee_tabla(ruta):
    """Trabajos ya comprobados: {(esc, j): (hojas, fallos, mínimo)}."""
    ya = {}
    if not os.path.exists(ruta):
        return ya
    with open(ruta, encoding="utf-8") as fh:
        for ln in fh:
            p = ln.rstrip("\n").split("\t")
            if len(p) < 5 or p[0] == "esc":
                continue
            try:
                ya[(int(p[0]), int(p[1]))] = (int(p[2]), int(p[3]), None if p[4] == "" else float(p[4]))
            except ValueError:
                continue
    return ya


def opcion(args, nombre, defecto):
    if nombre in args:
        i = args.index(nombre)
        v = args[i + 1]
        del args[i:i + 2]
        return v
    return defecto


def principal(argv):
    args = list(argv[1:])
    try:
        procs = int(opcion(args, "--procs", "2"))
        cada = max(1, int(opcion(args, "--cada", "1")))
        max_seg = float(opcion(args, "--max-seg", "1e9"))
        topl = int(opcion(args, "--topl", "15"))
        tabla = opcion(args, "--tabla", None)
    except (ValueError, IndexError):
        print(__doc__)
        return 2
    if len(args) != 3:
        print(__doc__)
        return 2
    ruta_cab, carpeta, ruta_ver = args
    cabecera = json.load(open(ruta_cab, encoding="utf-8"))
    tabla = tabla or (carpeta.rstrip("/") + ".preverificado.tsv")
    t0 = time.time()
    carga_verificador(ruta_ver, cabecera)
    print("comprobación por trozos con la hoja del verificador A (Arb, %d bits): cuerpos %s, cota %s"
          % (V.PREC, cabecera["bodies"], cabecera["tau"]), flush=True)
    if not V.check_global(cabecera, lambda s: None):
        print("PARADA: la cabecera no pasa las comprobaciones globales del verificador")
        return 1
    hechos = lee_paquetes(carpeta)
    ya = lee_tabla(tabla)
    tareas = [(e, j, f, d, nb, h, topl) for (e, j), (f, d, nb, h) in sorted(hechos.items())
              if (e, j) not in ya and (j * 2654435761 + e) % cada == 0]
    tareas.sort(key=lambda t: -t[4])            # los trabajos grandes, primero
    hojas_pend = sum(t[5] for t in tareas)
    print("trabajos acabados en los paquetes: %d · ya comprobados antes: %d · por comprobar ahora: %d (%d hojas)"
          % (len(hechos), len(ya), len(tareas), hojas_pend), flush=True)
    nuevos = 0
    hojas = 0
    fallos = 0
    primero = None
    nueva_tabla = not os.path.exists(tabla)
    with open(tabla, "a", encoding="utf-8") as fh:
        if nueva_tabla:
            fh.write("esc\tj\thojas\tfallos\tminimo\tsegundos\n")
        if tareas:
            with Pool(procs, initializer=inicia, initargs=(ruta_ver, cabecera)) as P:
                ultimo = time.time()
                for (e, j, nh, nf, mn, pf, sg) in P.imap_unordered(comprueba_trabajo, tareas, 1):
                    fh.write("%d\t%d\t%d\t%d\t%s\t%.1f\n" % (e, j, nh, nf, "" if mn is None else repr(mn), sg))
                    fh.flush()
                    ya[(e, j)] = (nh, nf, mn)
                    nuevos += 1
                    hojas += nh
                    fallos += nf
                    if nf and primero is None:
                        primero = "trabajo %d/%d: %s" % (e, j, pf)
                        print("FALLO en %s" % primero, flush=True)
                    if time.time() - ultimo > 60:
                        ultimo = time.time()
                        print("  ... %d trabajos, %d hojas comprobadas ahora, fallos %d, %.0f s"
                              % (nuevos, hojas, fallos, time.time() - t0), flush=True)
                    if time.time() - t0 > max_seg:
                        print("  se para por tiempo; lo hecho queda anotado", flush=True)
                        P.terminate()
                        break
    tot_h = sum(v[0] for v in ya.values())
    tot_f = sum(v[1] for v in ya.values())
    minimos = [v[2] for v in ya.values() if v[2] is not None]
    tau = cabecera["tau"]
    print("comprobado en total: %d trabajos, %d hojas, fallos %d" % (len(ya), tot_h, tot_f))
    if minimos:
        print("cota mínima rigurosa entre lo comprobado: %.13f  (cota pedida: %s)" % (min(minimos), tau))
    pend = sum(1 for k in hechos if k not in ya)
    print("trabajos acabados sin comprobar todavía: %d" % pend)
    print("RESULTADO DE LA COMPROBACIÓN POR TROZOS: %s" % ("sin fallos" if tot_f == 0 else "HAY FALLOS"))
    return 0 if tot_f == 0 else 1


if __name__ == "__main__":
    sys.exit(principal(sys.argv))
