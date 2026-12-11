# Reproduction

Requirements: Python 3 with `python-flint` (0.6 or later), a C compiler, GMP and MPFR with their
headers, `git`.  All commands are run from the root of this packet.

## 1. Integrity

```bash
shasum -a 256 -c SHA256SUMS
```

## 2. The certificate

Download `cert_c3579_08372.bin.gz` from Zenodo, DOI [10.5281/zenodo.25091216](https://doi.org/10.5281/zenodo.25091216) (SHA-256 `163c976de01f9b883779c3a67986acafbbf2845602dca9564833bd5cd34f22df`), then

```bash
mkdir -p work
gunzip -c cert_c3579_08372.bin.gz > work/cert.bin
shasum -a 256 work/cert.bin
```

Expected SHA-256 of `work/cert.bin`: `5c7f88c32c595bb1e7e6ba971fae3d6862248bcda59b687016788d72615e413e` (6,407,112,957 bytes).

## 3. The four checkers, from their authors' repositories

```bash
git clone https://github.com/willk30/optimization-certificates.git work/kir
git -C work/kir checkout c6c6d4ebd679498c44b696d068f20d947310f642
git clone https://github.com/rpinho/math-certificates.git work/pinho
git -C work/pinho checkout af62ceb864979f5f1c84c085c93db925a1eabdc0

HDR=certificates/cert_c3579_08372.hdr.json
N=6        # number of processes

# A: Kirschenman, Arb balls, 128 bits
python3 -I work/kir/c13b-lower/verify/verify_arb.py $HDR work/cert.bin --procs $N

# B: Kirschenman, C + MPFR, 160 bits
cc -O2 -o work/verify_mpfr work/kir/c13b-lower/verify/verify_mpfr.c \
   -I/opt/homebrew/include -L/opt/homebrew/lib -lmpfr -lgmp -lpthread
./work/verify_mpfr $HDR work/cert.bin $N

# R: checker of Pinho's packet, exact rationals + Arb
python3 -I work/pinho/c13b/round2/referee/referee_check.py $HDR work/cert.bin --procs $N

# C: independent verifier of Pinho's packet, C + MPFR 256 bits + GMP rationals
cc -O3 -o work/verify_indep work/pinho/c13b/round2/producer/verify_indep.c \
   -I/opt/homebrew/include -L/opt/homebrew/lib -lmpfr -lgmp -lpthread -lm
./work/verify_indep $HDR work/cert.bin $N
```

On Linux drop the `/opt/homebrew` flags or point `-I`/`-L` to your GMP/MPFR prefix.

Expected: each program ends with `PASS`, with 16,136,184 leaves, 0 failures, and smallest
certified leaf bound `0.8372002000315703`.  `verify_indep.c` was not run on the main certificate (it needs about 47 GB of memory for this certificate; the machine has 8 GB); it was run on the calibration certificate of [controls/](controls/).  Pinned SHA-256 of the sources:

```
b05ca6e090f9ffee5b87d68666133cb0d843b824577cdc9a18a65bce65dc2828  c13b-lower/verify/verify_arb.py
415f6facf5fa5bce68c109f7ecfaa1f1ee76f71c230978bdd7212b5f097fde71  c13b-lower/verify/verify_mpfr.c
8ce3ff8ca3e2ce92817d860df0947f1ba996eb73828d61bc06c8925d0c3769a0  c13b-lower/search/make_header.py
af2d16165231c93b148081b289c1ba277b128dd93fd9202a5b9c1cc7bf8c3b44  c13b/round2/referee/referee_check.py
b7db78f9d88cb4c1f5d687f54febbcbe75b043c62a431aece497847dcb508395  c13b/round2/producer/verify_indep.c
```

The script [search/verificar.sh](search/verificar.sh) does all of the above in one go (its
messages are in Spanish): it fetches the sources, checks these hashes, builds what has to be
built and runs the checkers.

## 4. Negative controls

```bash
python3 controls/negative_controls.py \
   controls/calibration/c5_083.hdr.json work/c5_083.bin \
   controls/calibration/c35_08347.hdr.json work/c35_08347.bin \
   work/ctl work/negative_controls.txt 8373/10000 2093/2500 controls/verifiers.example.json
```

after decompressing the two calibration certificates into `work/` and adapting the paths in
`controls/verifiers.example.json`.  Expected: fifteen controls, all rejected by all checkers.
The recorded output is [controls/negative_controls_c5_083.txt](controls/negative_controls_c5_083.txt).

## 5. Regenerating the certificate (optional)

The search is not needed to check the bound.  To run it again:

```bash
cc -O3 -o busca_rb search/busca_rb.c -lm -lpthread
# search with H threads for at most S seconds; can be interrupted and repeated until no job is left
RB_SUELO=0.05 RB_PHI=3 RB_TOPE_NODOS=4000 ./busca_rb 3,5,7,9 32 0.8372 0.2109375 15 H jobs 2e-7 trabaja S
# progress ("trabajos_pendientes": 0 means finished)
./busca_rb 3,5,7,9 32 0.8372 0.2109375 15 1 jobs 2e-7 estado
# assemble the tree and write the exact header
./busca_rb 3,5,7,9 32 0.8372 0.2109375 15 1 jobs 2e-7 une cert.bin > cert.json
python3 -I work/kir/c13b-lower/search/make_header.py cert.json cert.hdr.json 2093/2500
```

Arguments: bodies, arc grid, threshold, translation cut-off, number of forced cuts, threads, job
directory, margin of the search over the threshold, order (`trabaja` = work, `estado` = status,
`une` = assemble).  The run recorded here took 64,337 s of processor time on Apple M2, 8 cores, macOS 26.5.2 (arm64).  A new
run may produce a different tree (see METHOD.md, section 4); what matters is that the checkers
accept it.
