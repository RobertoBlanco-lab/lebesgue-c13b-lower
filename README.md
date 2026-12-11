# A lower bound of 0.8372 for Lebesgue's universal covering problem

Let $C_{13b}$ be Lebesgue's universal covering constant: the least area of a convex set in the
plane that contains a congruent copy of every planar set of diameter $1$
(constant 13b of the [Optimization Constants](https://teorth.github.io/optimizationproblems/constants/13b.html) repository).

**Claim.** $C_{13b} > 2093/2500 = 0.8372$.

The statement is computer-assisted and unrefereed. It rests on the analytic reduction of
Will Kirschenman [Kir2026], which is itself unrefereed, and on a certificate in his format that
three independent programs, none of them written by us and none of them modified, accept in full.

| lower bound | source | test bodies |
|---|---|---|
| 0.832 | Brass and Sharifi [BS2005] | disc, equilateral triangle, regular pentagon |
| 0.8344* | Mishra [M2026] | disc, Reuleaux triangle, Reuleaux pentagon |
| 0.8366* | Tomar [Tom2026] | disc, regular Reuleaux 3-, 5-, 7-, 9-gons |
| 0.83645* | Kirschenman [Kir2026] | disc, regular Reuleaux 3-, 5-, 7-gons |
| 0.83670* | Pinho [Pinho2026] | disc, regular Reuleaux 3-, 5-, 7-, 9-gons |
| **0.8372*** | this packet | disc, regular Reuleaux 3-, 5-, 7-, 9-gons |

The gain over the best bound listed so far is $1/2000$.  The test bodies are the five that
Gibbs used for an empirical estimate [Gib2014] and that Tomar was the first to certify [Tom2026].
Their hull area has numerical minimum $0.8372950062$ over all placements (Tomar reports
$0.83730$; our own computation is in [numerics/](numerics/)), so, up to floating-point error, no
bound obtained from these five bodies can reach $0.8373$: the certified value is
$9.5\cdot 10^{-5}$ below the limit of the family.

## The certificate

Bodies: the disc $D$ of radius $1/2$ and the regular Reuleaux polygons $B_3, B_5, B_7, B_9$ of
width $1$.  By Kirschenman's reduction it suffices to bound from below the area of
$\operatorname{conv}(D \cup B_3' \cup B_5' \cup B_7' \cup B_9')$ over the placements of an
$11$-dimensional box; outside it a translation cut-off lemma applies.

- **Parameter box.** Translations in $[-27/128, 27/128]$ (with $y_3 \in [0, 27/128]$ by
  reflection), rotations in $[0, 161/128]$ for $B_5$, $[0, 921/1024]$ for $B_7$ and
  $[0, 179/256]$ for $B_9$.  These are the parameters of [Pinho2026]; arc grid $K = 32$
  (768 body points, of which 744 on arcs), disc grid $65536$.
- **Tree.** 32,272,367 nodes and 16,136,184 leaves (16,131,256 Taylor leaves, 4,928 excluded),
  maximal depth 111.  7,968,971 leaves carry a convex combination of several witness polygons.
- **Smallest certified leaf bound.** `0.8372002000315703` (verifier A), that is `2.0003e-07` above $2093/2500$.
- **Cut-off.** $f(d_n(27/128)) \ge 0.838951818719 > 2093/2500$ for $n = 3, 5, 7, 9$
  (smallest value at $n = 3$).
- **Files.** `cert_c3579_08372.bin`: 6,407,112,957 bytes, SHA-256 `5c7f88c32c595bb1e7e6ba971fae3d6862248bcda59b687016788d72615e413e`.
  Header `cert_c3579_08372.hdr.json`: SHA-256 `f3ead315adab43ef6b6cda0beeffed3d3dea27a99f9cb5d3da9b2277769863c1`.
  The compressed certificate `cert_c3579_08372.bin.gz` (636,157,636 bytes, SHA-256 `163c976de01f9b883779c3a67986acafbbf2845602dca9564833bd5cd34f22df`) exceeds GitHub's file limit and is archived at Zenodo, DOI [10.5281/zenodo.25091216](https://doi.org/10.5281/zenodo.25091216).

## Verification

| | program | author | arithmetic | result | wall time |
|---|---|---|---|---|---|
| A | `verify_arb.py` | Kirschenman | Arb balls, 128 bits | PASS | 6,578 s |
| B | `verify_mpfr.c` | Kirschenman | MPFR endpoint intervals, 160 bits | PASS | 8,272 s |
| R | `referee_check.py` | from Pinho's packet | exact rationals and Arb balls, 128 bits | PASS | 5,468 s |
| C | `verify_indep.c` | from Pinho's packet | MPFR intervals, 256 bits, and GMP rationals | not run on this certificate | |

- A and B are Kirschenman's verifiers at commit `c6c6d4ebd679498c44b696d068f20d947310f642` of
  [willk30/optimization-certificates](https://github.com/willk30/optimization-certificates/tree/c6c6d4ebd679498c44b696d068f20d947310f642/c13b-lower),
  the version cited on the 13b page.  R and C come from
  [rpinho/math-certificates](https://github.com/rpinho/math-certificates/tree/af62ceb864979f5f1c84c085c93db925a1eabdc0/c13b/round2)
  at commit `af62ceb864979f5f1c84c085c93db925a1eabdc0`, also the version cited there.  They
  are fetched from their authors' repositories at verification time, their SHA-256 are checked
  against the pinned values, and none is shipped in this packet.  `verify_indep.c` was not run on the main certificate (it needs about 47 GB of memory for this certificate; the machine has 8 GB); it was run on the calibration certificate of [controls/](controls/).
- Machine and software of this run: Apple M2, 8 cores, macOS 26.5.2 (arm64); python 3.13.5; python-flint 0.9.0; MPFR 4.2.2, GMP 6.3.0; Apple clang version 21.0.0 (clang-2100.1.1.101).
  Verifier outputs are in [logs/](logs/).
- **Negative controls.** Fifteen tampered copies of a certificate of the same family and format
  (threshold raised, boxes merged, orientation reversed, weights inflated, negative or NaN, disc
  arcs overlapping, rotation range cut, cut-off broken, wrong or out-of-range body points, file
  truncated, split coordinate changed, bodies dropped, false exclusion) are rejected by all four
  programs.  See [controls/](controls/).

## What is new, and what is not

Nothing in the analysis is new.  The reduction, the witnesses (star polygons with vertices at
grid points of the bodies and arcs of the disc), the second-order Taylor bound with interval
Hessian, the translation cut-off, the certificate format and the two reference verifiers are
Kirschenman's.  The five bodies are those of Gibbs and Tomar.  The parameter box, with the
translation cut-off $27/128$ and the arc grid $32$, is Pinho's.  Witnesses that use only some of
the bodies are not new either.  Pinho's certificate has leaves with four bodies and with fewer;
the report of his referee notes that they need no extra lemma, and his producer report describes
a search in two stages, first with the four bodies $D, B_3, B_5, B_7$ in eight coordinates and
then with all five ([Pinho2026], `referee/REFEREE.md`, item 6, and
`referee/sources/producer-report.md`, Section 2).

What this packet adds is the threshold, and the search that reaches it.  The search program
[search/busca_rb.c](search/busca_rb.c) is derived from Kirschenman's `c13b_search.c` and differs
from it in two ways, described in [METHOD.md](METHOD.md):

1. **Witnesses by levels.**  The two stages become a ladder.  A box is first tested with the
   disc and $B_3$ only, then with $B_5$ added, then $B_7$, then $B_9$, and a rule decides on
   each box whether to cut in the coordinates of the current level or to pass to the next one.
   The hull of a subfamily is contained in the hull of the whole family, so a bound obtained
   from a subfamily is valid, and it does not depend on the placement of the bodies left out:
   such a box needs no subdivision in their coordinates.
   In this run 45 % of the leaves are closed without $B_{9}$, and 2 % without $B_{7}$ and $B_{9}$.
2. **Resumable jobs.**  Kirschenman's search already cuts the root box into jobs for its
   threads.  Here each finished job is written to disc and a job that grows too large is
   replaced by its $32$ children, so the search can be stopped and resumed, and the tree is
   assembled at the end.

The search program is not trusted: it only proposes boxes, witnesses and weights.

## Caveats

- Kirschenman's reduction ([PROOF.md](https://github.com/willk30/optimization-certificates/blob/c6c6d4ebd679498c44b696d068f20d947310f642/c13b-lower/PROOF.md)
  of [Kir2026]) is unrefereed, and this certificate depends on it without change.
- This packet has not been reviewed by a third party.  An asterisk on the 13b table is appropriate.
- Prepared with AI assistance (see [CREDITS.md](CREDITS.md)).  The search and the
  verifications reported here were run by the author on his own computer.

## Contents

- [METHOD.md](METHOD.md): what the search does, parameters, statistics.
- [REPRODUCE.md](REPRODUCE.md): commands to check the certificate and to regenerate it.
- [CREDITS.md](CREDITS.md): attribution and references.
- [certificates/](certificates/): header, certificate (gzip), SHA-256.
- [search/](search/): the search program and the scripts used to run it.
- [controls/](controls/): negative controls and the calibration certificate they run on.
- [numerics/](numerics/): near-minimal placement of the five bodies (numerical, not certified).
- [logs/](logs/): outputs of the search and of the four verifiers.

## References

- [BS2005] P. Brass, M. Sharifi, *A lower bound for Lebesgue's universal cover problem*,
  Internat. J. Comput. Geom. Appl. 15 (2005), 537–544. DOI 10.1142/S0218195905001828.
- [Gib2014] P. Gibbs, *A new slant on Lebesgue's universal covering problem*, arXiv:1401.8217.
- [Kir2026] W. Kirschenman, *c13b-lower*: proof, certificate and verifiers for $C_{13b} \ge 0.83645$,
  https://github.com/willk30/optimization-certificates/tree/c6c6d4ebd679498c44b696d068f20d947310f642/c13b-lower
- [M2026] U. Mishra, *Curves of constant width and a lower bound for Lebesgue's universal covering problem*, arXiv:2608.30538.
- [Pinho2026] R. Pinho, *C13b round 2 certificate* ($C_{13b} \ge 0.83670$),
  https://github.com/rpinho/math-certificates/tree/af62ceb864979f5f1c84c085c93db925a1eabdc0/c13b/round2
- [Tom2026] T. S. Tomar, *A lower bound of 0.8366 for Lebesgue's universal covering problem*,
  DOI 10.5281/zenodo.23509970.

Author: Roberto Blanco Gómez (León, Spain), ORCID 0009-0004-6946-8389, with his mathematical
engine SyntheticMind, created by him.  Date of this packet: 11 December 2026.
