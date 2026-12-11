# Search program and scripts

- `busca_rb.c`: the search program (derived from Kirschenman's `c13b_search.c`; see the header of
  the file and METHOD.md).  Build: `cc -O3 -o busca_rb busca_rb.c -lm -lpthread`.
  Orders: `trabaja` (work for a number of seconds), `estado` (status), `une` (assemble the tree).
  Comments are in Spanish.
- `correr.sh`: runs the search for the parameters of this packet; can be stopped and relaunched.
- `estado.sh`: progress of the search.
- `verificar.sh`: assembles the certificate, fetches the four checkers from their authors'
  repositories at the pinned commits, checks their SHA-256 and runs them.
- `empaquetar.sh`, `rellena.py`: build this packet; every figure in the documents is read from
  the logs of the run.

The scripts print their messages in Spanish.  They were written for the author's machine
(macOS, Apple silicon) and also run on Linux.
