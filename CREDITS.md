# Credits

**Author.** Roberto Blanco Gómez (León, Spain), ORCID
[0009-0004-6946-8389](https://orcid.org/0009-0004-6946-8389), with his mathematical engine
SyntheticMind, created by him.

**Use of AI.** This packet was prepared with AI assistance: Claude (Anthropic) was used as an
assistant for programming, for exploratory computations and for drafting.  The search and the
verifications reported in [logs/](logs/) were run by the author on his own computer, and the
references and statements of this packet were reviewed by him.

## What this packet owes to others

- **The problem.** H. Lebesgue, letter to J. Pál, 1914; J. Pál, *Über ein elementares
  Variationsproblem*, Danske Mat.-Fys. Meddelelser III, 2 (1920).
- **Lower bounds by test sets.** G. Elekes, *Generalized breadths, circular Cantor sets, and the
  least area UCC*, Discrete Comput. Geom. 12 (1994), DOI 10.1007/BF02574391; P. Brass and
  M. Sharifi [BS2005].
- **Bodies of constant width as test sets.** P. Gibbs [Gib2014, Section 2] used the disc and
  the regular Reuleaux polygons with 3, 5, 7 and 9 sides for an empirical estimate;
  U. Mishra [M2026] certified a bound with the disc, the Reuleaux triangle and the Reuleaux
  pentagon; T. S. Tomar [Tom2026] was the first to certify a bound with the five bodies used
  here, and gave the numerical minimum $0.83730$ of the family.
- **Reduction, certificate format and verifiers.** W. Kirschenman [Kir2026]: the reduction to a
  parameter box with a translation cut-off, the star-polygon witnesses with convex weights, the
  second-order Taylor bound with interval Hessian, the binary certificate format, and the two
  independent verifiers `verify_arb.py` and `verify_mpfr.c`.  They are used here without change,
  fetched from his repository at commit `c6c6d4ebd679498c44b696d068f20d947310f642`.
- **Search program.** [search/busca_rb.c](search/busca_rb.c) is a derived work of
  Kirschenman's `c13b_search.c` (MIT licence).  The witness construction, the ball arithmetic,
  the Taylor bound, the simplex routine and the cut of the root box into jobs for the threads
  are his.  The level rule and the storage, splitting and resumption of jobs are ours.
  [controls/negative_controls.py](controls/negative_controls.py) is likewise derived from his
  `negative_controls.py`.
- **Five-body certificate in Kirschenman's format.** R. Pinho [Pinho2026] produced the first
  one, for $0.83670$.  We use his parameter box (translation cut-off $27/128$, arc grid $32$).
  His certificate already uses witnesses on part of the bodies (leaves with four bodies or
  fewer), and his reports describe a search in two stages, four bodies first; the level rule of
  this packet extends that idea to every level.  His search program is not published and was
  not used here.
  Two programs of his packet, `referee/referee_check.py` and `producer/verify_indep.c`, are used
  here without change as further independent checkers, fetched from his repository at commit
  `af62ceb864979f5f1c84c085c93db925a1eabdc0`.
- **Software.** FLINT/Arb through python-flint; GNU MPFR and GMP.

## References

- [BS2005] P. Brass, M. Sharifi, *A lower bound for Lebesgue's universal cover problem*,
  Internat. J. Comput. Geom. Appl. 15 (2005), 537–544. DOI 10.1142/S0218195905001828.
- [Gib2014] P. Gibbs, *A new slant on Lebesgue's universal covering problem*, arXiv:1401.8217.
- [Kir2026] W. Kirschenman, *c13b-lower*,
  https://github.com/willk30/optimization-certificates/tree/c6c6d4ebd679498c44b696d068f20d947310f642/c13b-lower
- [M2026] U. Mishra, *Curves of constant width and a lower bound for Lebesgue's universal
  covering problem*, arXiv:2608.30538.
- [Pinho2026] R. Pinho, *C13b round 2 certificate*,
  https://github.com/rpinho/math-certificates/tree/af62ceb864979f5f1c84c085c93db925a1eabdc0/c13b/round2
- [Tom2026] T. S. Tomar, *A lower bound of 0.8366 for Lebesgue's universal covering problem*,
  DOI 10.5281/zenodo.23509970; code at
  https://github.com/tejasvi/lebesgue-cover-bound/tree/10af98606c98ca9ffd0d9f402cae1e2efe74b792
