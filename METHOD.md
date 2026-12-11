# Method

This note describes the search that produced the certificate.  The search is not part of the
proof: it only proposes boxes, witness polygons and weights, and every one of them is checked
again by the verifiers.  The proof is Kirschenman's reduction [Kir2026, PROOF.md] applied to the
certificate, and nothing in that reduction is changed here.

## 1. Setting

Let $D$ be the disc of radius $1/2$ centred at the origin and $B_n$ the regular Reuleaux
$n$-gon of width $1$.  A convex universal cover contains congruent copies of $D$, $B_3$, $B_5$,
$B_7$ and $B_9$, hence its area is at least

$$ M = \min \ \operatorname{area}\,\operatorname{conv}\bigl(D \cup B_3' \cup B_5' \cup B_7' \cup B_9'\bigr) $$

over all placements of the four polygons.  After the normalisations of [Kir2026] a placement is a
point $p = (x_3, y_3;\ x_5, y_5, \varphi_5;\ x_7, y_7, \varphi_7;\ x_9, y_9, \varphi_9)$ of an
$11$-dimensional box, and placements with some polygon translated by $T = 27/128$ or more are
handled by a separate lemma.

A *witness* at a placement is a star-shaped polygon around the origin whose vertices are grid
points of the placed polygons and whose sides may be replaced by arcs of $D$.  Its area is a
lower bound for the hull area at that placement, and, as long as the cyclic order of its
vertices is preserved, at every placement of a box.  A leaf of the certificate is a box together
with one witness, or several with convex weights, for which a second-order Taylor expansion at
the centre, with an interval bound for the Hessian, gives a lower bound above the threshold on
the whole box.  The certificate is a binary tree of midpoint cuts of the root box with such a
leaf at every end.

## 2. Where the cost is

With the threshold $\tau = 0.8372$ and $M \approx 0.837295$ the room at the minimisers is
$9.5 \cdot 10^{-5}$.  The grid of $32$ points per arc already takes $1.2 \cdot 10^{-5}$ of it at
the minimiser, and the Taylor remainder has to fit in what is left.  Near the minimisers the
boxes must therefore be small in all eleven coordinates at once, and that region dominates the
size of the tree.  Away from the minimisers, on the other hand, most of the box can be settled
without looking at all the bodies.

## 3. Witnesses by levels

Write level $\ell$ for the subfamily made of $D$ and the first $\ell$ polygons in the order
$B_3, B_5, B_7, B_9$.  Since

$$ \operatorname{conv}(D \cup B_3' \cup \dots) \ \supseteq\ \operatorname{conv}(\text{bodies of level } \ell), $$

a witness whose vertices lie on bodies of level $\ell$ only is still a witness for the whole
family, and its area does not depend on the coordinates of the polygons that are left out.  A box
closed at level $\ell$ therefore needs no cut in those coordinates.

This observation is not new.  The certificate of [Pinho2026] already contains leaves whose
witnesses use four of the bodies, or fewer; the report of his referee records that they are
instances of the same lemma (`referee/REFEREE.md`, item 6), and his producer report describes a
search in two stages, with the bodies $D, B_3, B_5, B_7$ in eight coordinates first
(`referee/sources/producer-report.md`, Section 2).  His search program is not published.  What
is added here is the use of every level, from $D$ and $B_3$ upwards, and the rule that decides
at which level a box is cut.

For each box the search tries the levels in increasing order.  At level $\ell$ it takes the
witness at the centre restricted to that level and computes its *surplus* (value at the centre
minus the threshold) and its *loss* (value at the centre minus the Taylor lower bound on the
box).

- If the surplus is not positive, the subfamily cannot settle this box, and the next level is tried.
- If the bound exceeds the threshold, the box becomes a leaf.  When a single witness falls short
  by less than $3\cdot10^{-3}$, witnesses taken at shifted centres are added and convex weights
  are chosen by a small linear programme, as in Kirschenman's search, but only with shifts in the
  coordinates of the level.
- Otherwise the level is kept, and the box is cut along the coordinate of that level with the
  largest share of the loss, provided the level is still promising: the loss is at most three
  times the surplus, the surplus exceeds $2\cdot10^{-6}$, and the box is wider than $0.05$ in
  some coordinate of the level.  If not, the next level is tried.

At the last level the rule is Kirschenman's: cut along the coordinate with the largest loss.
The three constants ($3$, $2\cdot10^{-6}$, $0.05$) were fixed after trials on one job of the
expensive region; they affect the size of the tree and nothing else.  As a safeguard, a job
whose depth exceeds $140$ is recomputed with all bodies from the start.

No change to the format is needed: the verifiers accept any witness with vertices on the grid
of the bodies, whether or not every body is used.

Leaves of this run by the level at which they were closed:

| level | bodies allowed in the witnesses | leaves | share |
|---|---|---|---|
| 1 | $D$, $B_{3}$ | 25,493 | 0.2 % |
| 2 | $D$, $B_{3}$, $B_{5}$ | 324,057 | 2.0 % |
| 3 | $D$, $B_{3}$, $B_{5}$, $B_{7}$ | 6,969,767 | 43.2 % |
| 4 | $D$, $B_{3}$, $B_{5}$, $B_{7}$, $B_{9}$ | 8,811,939 | 54.6 % |

## 4. Jobs

As in Kirschenman's search, the root box is first cut at midpoints into jobs for the threads.
Here it is cut $15$ times, cycling through the coordinates $x_3, y_3, x_5, y_5, \varphi_5$ only,
which gives $2^{15}$ jobs.  Each job is searched independently
and its subtree is appended to a file as soon as it is finished.  A job that exceeds $4000$ nodes
is abandoned and replaced by its $32$ children (five further cuts), down to $2^{25}$ boxes.
The search can be interrupted at any moment and resumed, or shared among machines.  At the end the
subtrees are written in preorder under the forced cuts, which gives a single tree in
Kirschenman's format.

The tree depends on the floating-point arithmetic of the machine through the choice of cuts, so
a new run on another machine may give a slightly different tree.  Any tree that the verifiers
accept proves the bound.

## 5. Parameters and statistics of this run

| | |
|---|---|
| bodies | $D$, $B_3$, $B_5$, $B_7$, $B_9$ |
| threshold | $\tau = 2093/2500$; the search aims at $\tau + 2\cdot10^{-7}$ |
| translation cut-off | $T = 27/128$ |
| arc grid, disc grid | $K = 32$, $65536$ |
| jobs finished | 44,579 |
| nodes, leaves | 32,272,367, 16,136,184 |
| leaves with several witnesses | 7,968,971 |
| maximal depth | 111 |
| processor time of the search | 64,337 s on Apple M2, 8 cores, macOS 26.5.2 (arm64) |
| smallest leaf bound seen by the search | `0.837200200032` |

Command line: see [REPRODUCE.md](REPRODUCE.md).

## 6. The limit of the family

The file [numerics/near_optimal_placement_c3579.json](numerics/near_optimal_placement_c3579.json)
gives, in the coordinates of the certificate, a placement of the five bodies with hull area
$0.8372950062$.  The value was obtained by minimising the exact area of the hull, written arc by
arc, from many starting points, and it agrees to $10^{-11}$ with the inscribed-polygon area
computed by the exploration script of [Kir2026] with $2^{20}$ directions.  It is a floating-point
value, not a certified one.  It shows that these five bodies cannot give $0.8373$, so that any
further progress on the lower bound needs other test bodies.
