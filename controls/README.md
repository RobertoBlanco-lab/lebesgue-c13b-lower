# Negative controls

`negative_controls.py` builds fifteen tampered copies of a valid certificate and its header and
runs every checker on each of them.  A control counts as passed only if all checkers exit with a
non-zero status.  The script is derived from Kirschenman's `verify/negative_controls.py`, which
is written for his four-body family; eleven tamper categories are his and four are added
(out-of-range point index, false exclusion leaf, negative weight, NaN weight).

The controls are run on a small certificate of the same family, with the same parameter box, arc
grid and format as the main one, and threshold $83/100$:

- `calibration/c5_083.bin.gz`, `calibration/c5_083.hdr.json`: disc and Reuleaux 3-, 5-, 7-, 9-gons,
  $T = 27/128$, $K = 32$, threshold $83/100$; 4,667 leaves.  Accepted by the four checkers.
- `calibration/c35_08347.bin.gz`, `calibration/c35_08347.hdr.json`: disc and Reuleaux 3-, 5-gons,
  threshold $8347/10000$; 4,274 leaves.  Used for the control "dropped bodies": offered as a proof
  of $2093/2500$, it must be rejected.

Recorded output: `negative_controls_c5_083.txt` (run on Apple M2, 8 cores, macOS 26.5.2 (arm64)).
`verifiers.example.json` shows the form of the last argument.
