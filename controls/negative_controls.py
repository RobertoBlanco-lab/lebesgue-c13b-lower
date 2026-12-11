#!/usr/bin/env python3
"""
Negative controls for C13b lower-bound certificates in Kirschenman's binary format, for any list
of bodies in the header (written for the five-body family D, B3, B5, B7, B9).

It builds tampered copies of a VALID certificate/header and confirms that EVERY verifier listed
in VERIFIERS.json rejects every one of them (non-zero exit status).  A control that is not
rejected by all verifiers makes this script exit with status 1.

Author: Roberto Blanco Gomez, with his mathematical engine SyntheticMind (created by him).
Prepared with AI assistance (Claude, as assistant only).
Derived from verify/negative_controls.py by Will Kirschenman (MIT licence), which is written
for the family D, B3, B5, B7.  His eleven tamper categories are kept; four more are added
(out-of-range point index, false exclusion leaf, negative weight, not-a-number weight).

usage:
  negative_controls.py HEADER.json CERT.bin ALT_HEADER.json ALT_CERT.bin WORKDIR OUT.txt \
                       TAU_ABOVE TAU_DROPPED VERIFIERS.json
    HEADER/CERT      a valid certificate of the family under test
    ALT_HEADER/CERT  a valid certificate of a smaller family (control 'dropped bodies')
    TAU_ABOVE        rational above the numerical minimum of the family (e.g. 8373/10000)
    TAU_DROPPED      rational above the numerical minimum of the smaller family (e.g. 2093/2500)
    VERIFIERS.json   {"A": ["python3", "-I", "verify_arb.py", "{hdr}", "{cert}", "--quiet"], ...}
                     "{hdr}" and "{cert}" are replaced by the paths of each tampered pair.
"""
import json
import os
import shutil
import struct
import subprocess
import sys
from fractions import Fraction

MAX_NODES = 50_000_000


def payload_end(buf, pos):
    """Position just after the payload of a Taylor leaf whose payload starts at pos."""
    nw = buf[pos]
    pos += 1
    for _ in range(nw):
        pos += 8
        n = struct.unpack_from('<H', buf, pos)[0]
        pos += 2
        for _ in range(n):
            v = struct.unpack_from('<i', buf, pos)[0]
            pos += 4
            if v < 0:
                pos += 4
    return pos


def scan(buf, npar):
    """Preorder walk.  Returns a list of (pos, kind, end, box) with kind in 's', 'e', 'l';
    box is a tuple of (index, level) per coordinate (as in the verifiers)."""
    nodes = []
    pos = 8
    stack = [tuple((0, 0) for _ in range(npar))]
    while stack:
        if len(nodes) > MAX_NODES:
            raise RuntimeError('tree too large for this script')
        il = stack.pop()
        t = buf[pos]
        if t < npar:
            nodes.append((pos, 's', pos + 1, il))
            pos += 1
            i, l = il[t]
            lo = il[:t] + ((2 * i, l + 1),) + il[t + 1:]
            hi = il[:t] + ((2 * i + 1, l + 1),) + il[t + 1:]
            stack.append(hi)
            stack.append(lo)
        elif t == 254:
            nodes.append((pos, 'e', pos + 1, il))
            pos += 1
        elif t == 255:
            e = payload_end(buf, pos + 1)
            nodes.append((pos, 'l', e, il))
            pos = e
        else:
            raise RuntimeError('bad node byte %d at %d' % (t, pos))
    if pos != len(buf):
        raise RuntimeError('trailing bytes after tree')
    return nodes


def items_of(buf, p):
    """List of (lambda_pos, count_pos, [(item_pos, value, is_run)]) for the Taylor leaf at p."""
    q = p + 1
    nw = buf[q]
    q += 1
    out = []
    for _ in range(nw):
        lp = q
        q += 8
        npos = q
        n = struct.unpack_from('<H', buf, q)[0]
        q += 2
        its = []
        for _ in range(n):
            v = struct.unpack_from('<i', buf, q)[0]
            if v >= 0:
                its.append((q, v, False))
                q += 4
            else:
                its.append((q, v, True))
                q += 8
        out.append((lp, npos, its))
    return out


def first_leaf(buf, nodes, pred):
    for (p, t, e, il) in nodes:
        if t == 'l' and pred(p, il):
            return p, e, il
    raise RuntimeError('no leaf fits this control')


def central_box(il, dom, pidx, T):
    """True if every translation coordinate of the box stays within T/2 in absolute value
    (then no body can be at distance >= T, so the exclusion lemma cannot apply)."""
    for (kx, ky, _kp) in pidx:
        for k in (kx, ky):
            lo, hi = dom[k]
            i, l = il[k]
            w = (hi - lo) / (1 << l)
            a = lo + w * i
            b = a + w
            if max(abs(a), abs(b)) > T / 2:
                return False
    return True


def build_controls(hdr, buf, alt_hdr_path, alt_cert_path, tau_above, tau_dropped):
    bodies = hdr['bodies']
    kg = hdr['KG']
    npar = 2 + 3 * (len(bodies) - 1)
    pidx = []
    k = 0
    for b in range(len(bodies)):
        if b == 0:
            pidx.append((k, k + 1, -1))
            k += 2
        else:
            pidx.append((k, k + 1, k + 2))
            k += 3
    dom = [(Fraction(a), Fraction(b)) for a, b in hdr['domain']]
    T = Fraction(hdr['texcl'])
    npts = kg * sum(bodies)
    last_off = kg * sum(bodies[:-1])          # first point of the last body = its corner 0
    nodes = scan(buf, npar)
    controls = []

    def add(name, desc, cert_bytes=None, hdr_obj=None, cert_file=None):
        controls.append((name, desc, cert_bytes, hdr_obj, cert_file))

    # C1 claimed threshold above the numerical minimum of the family
    h = dict(hdr)
    h['tau'] = tau_above
    add('tau_raised', 'claim tau = %s (above the numerical minimum of this family)' % tau_above, hdr_obj=h)

    # C2 insufficient subdivision: a split whose children are both leaves is replaced by its first child
    target = None
    for i in range(len(nodes) - 2):
        if nodes[i][1] == 's' and nodes[i + 1][1] == 'l' and nodes[i + 2][1] == 'l':
            target = i
            break
    if target is None:
        raise RuntimeError('no split with two leaf children')
    sp = nodes[target][0]
    l1s, l1e = nodes[target + 1][0], nodes[target + 1][2]
    l2e = nodes[target + 2][2]
    add('coarse_box', 'merge two sibling leaf boxes into their parent box (insufficient subdivision)',
        cert_bytes=bytes(buf[:sp] + buf[l1s:l1e] + buf[l2e:]))

    # C3 reversed orientation of one witness
    p, _e, _il = first_leaf(buf, nodes, lambda p, il: buf[p + 1] == 1)
    (lp, _npos, its) = items_of(buf, p)[0]
    seg_start = its[0][0]
    seg_end = its[-1][0] + (8 if its[-1][2] else 4)
    chunks = [bytes(buf[q:q + (8 if r else 4)]) for (q, _v, r) in its]
    b = bytearray(buf)
    b[seg_start:seg_end] = b''.join(reversed(chunks))
    add('reversed_orientation', 'reverse the cyclic order (clockwise polygon) of one witness', cert_bytes=bytes(b))

    # C4 weight inflated beyond a convex combination
    b = bytearray(buf)
    struct.pack_into('<d', b, lp, 2.0)
    add('lambda_sum_gt_1', 'set a witness weight to 2 (weights no longer sum to <= 1)', cert_bytes=bytes(b))

    # C5 disc run lengthened so that it overlaps the next sector
    p5, _e, _il = first_leaf(buf, nodes, lambda p, il: any(r for (_a, _b, its_) in items_of(buf, p) for (_q, _v, r) in its_))
    runpos = None
    for (_lp, _np, its2) in items_of(buf, p5):
        for (q, _v, r) in its2:
            if r:
                runpos = q
                break
        if runpos is not None:
            break
    b = bytearray(buf)
    m = struct.unpack_from('<i', b, runpos + 4)[0]
    struct.pack_into('<i', b, runpos + 4, (m + 12000) % 65536)
    add('disc_run_overlap', 'lengthen one disc arc of a witness by 12000 grid steps (sectors overlap)', cert_bytes=bytes(b))

    # C6 rotation range of the last body too short (6/n < 2 pi/n)
    h = json.loads(json.dumps(hdr))
    short = Fraction(6, bodies[-1])
    h['domain'][-1][1] = str(short)
    add('rotation_domain_short', 'rotation range of B_%d cut to [0, %s] < 2pi/%d (orientations dropped)' % (bodies[-1], short, bodies[-1]), hdr_obj=h)

    # C7 translation cut-off too small for the exclusion lemma
    h = json.loads(json.dumps(hdr))
    h['texcl'] = '1/8'
    add('translation_lemma_broken', 'translation cut-off T = 1/8 (header inconsistent; lemma f(d_n(T)) > tau fails)', hdr_obj=h)

    # C8 a corner of the first body replaced by a corner of the last body in one witness
    n0 = bodies[0]
    p8, _e, _il = first_leaf(buf, nodes, lambda p, il: buf[p + 1] == 1 and any((not r) and v < n0 for (_a, _b, its_) in items_of(buf, p) for (_q, v, r) in its_))
    (_lp8, _np8, its8) = items_of(buf, p8)[0]
    q8 = [q for (q, v, r) in its8 if (not r) and v < n0][0]
    b = bytearray(buf)
    struct.pack_into('<i', b, q8, last_off)
    add('wrong_body_point', 'swap a corner of B_%d for a corner of B_%d in one witness' % (n0, bodies[-1]), cert_bytes=bytes(b))

    # C9 truncated file
    add('truncated', 'drop the final 1000 bytes of the certificate', cert_bytes=bytes(buf[:-1000]))

    # C10 split coordinate of one internal node changed
    splits = [nd for nd in nodes if nd[1] == 's']
    sp2 = splits[min(5000, len(splits) // 2)][0]
    b = bytearray(buf)
    b[sp2] = (b[sp2] + 3) % npar
    add('split_dim_changed', 'change the split coordinate of one internal node', cert_bytes=bytes(b))

    # C11 dropped bodies: certificate of a smaller family offered at a threshold above its minimum
    h = json.load(open(alt_hdr_path))
    h['tau'] = tau_dropped
    add('dropped_bodies', 'certificate for bodies %s only, claimed at tau = %s' % (h['bodies'], tau_dropped),
        hdr_obj=h, cert_file=alt_cert_path)

    # C12 point index outside the grid
    b = bytearray(buf)
    struct.pack_into('<i', b, q8, npts + 7)
    add('point_index_out_of_range', 'replace one witness vertex by a point index beyond the grid', cert_bytes=bytes(b))

    # C13 false exclusion: a Taylor leaf near the centre of the translation box declared "excluded"
    pc, ec, _il = first_leaf(buf, nodes, lambda p, il: central_box(il, dom, pidx, T))
    add('false_exclusion', 'declare a central box (all translations within T/2) excluded by the cut-off lemma',
        cert_bytes=bytes(buf[:pc] + bytes([254]) + buf[ec:]))

    # C14 negative weight
    b = bytearray(buf)
    lam = struct.unpack_from('<d', b, lp)[0]
    struct.pack_into('<d', b, lp, -abs(lam) if lam != 0 else -1.0)
    add('negative_weight', 'make one witness weight negative', cert_bytes=bytes(b))

    # C15 weight that is not a number
    b = bytearray(buf)
    struct.pack_into('<d', b, lp, float('nan'))
    add('nan_weight', 'set one witness weight to NaN', cert_bytes=bytes(b))

    return controls


def run_controls(controls, hdr_path, cert_path, work, verifiers, timeout_s):
    os.makedirs(work, exist_ok=True)
    lines = []
    allok = True
    for (name, desc, cb, ho, cf) in controls:
        cpath = cert_path if cb is None and cf is None else (cf if cf else os.path.join(work, name + '.bin'))
        if cb is not None:
            with open(cpath, 'wb') as fh:
                fh.write(cb)
        hpath = hdr_path
        if ho is not None:
            hpath = os.path.join(work, name + '.hdr.json')
            with open(hpath, 'w') as fh:
                json.dump(ho, fh)
        rejected_by_all = True
        rows = []
        for key in sorted(verifiers):
            cmd = [a.replace('{hdr}', hpath).replace('{cert}', cpath) for a in verifiers[key]]
            try:
                r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout_s)
                code = r.returncode
                last = (r.stdout.strip().splitlines() or ['(no output)'])[-1]
            except subprocess.TimeoutExpired:
                code = 0
                last = '(timeout: counted as NOT rejected)'
            except OSError as e:
                code = 0
                last = '(could not run: %s; counted as NOT rejected)' % e
            rows.append('    %s: exit %d | %s' % (key, code, last[:150]))
            if code == 0:
                rejected_by_all = False
        allok = allok and rejected_by_all
        verdict = 'REJECTED by all' if rejected_by_all else '*** NOT REJECTED ***'
        block = '%-26s %s\n%s\n    => %s' % (name, desc, '\n'.join(rows), verdict)
        lines.append(block)
        print(block, flush=True)
        if cb is not None and os.path.exists(cpath):
            os.remove(cpath)
        if ho is not None and os.path.exists(hpath):
            os.remove(hpath)
    shutil.rmtree(work, ignore_errors=True)
    return lines, allok


def main(argv):
    if len(argv) != 10:
        print(__doc__)
        return 2
    hdr_path, cert_path, alt_hdr, alt_cert, work, out_path, tau_above, tau_dropped, ver_path = argv[1:10]
    hdr = json.load(open(hdr_path))
    verifiers = json.load(open(ver_path))
    with open(cert_path, 'rb') as fh:
        buf = bytearray(fh.read())
    if Fraction(tau_above) <= Fraction(hdr['tau']):
        print('TAU_ABOVE must exceed the header tau')
        return 2
    controls = build_controls(hdr, buf, alt_hdr, alt_cert, tau_above, tau_dropped)
    lines, allok = run_controls(controls, hdr_path, cert_path, work, verifiers, timeout_s=3600)
    tail = '\n\nverifiers: %s\ncontrols: %d\nALL CONTROLS REJECTED BY ALL VERIFIERS: %s\n' % (', '.join(sorted(verifiers)), len(controls), allok)
    with open(out_path, 'w') as fh:
        fh.write('\n'.join(lines) + tail)
    print(tail.strip())
    return 0 if allok else 1


if __name__ == '__main__':
    sys.exit(main(sys.argv))
