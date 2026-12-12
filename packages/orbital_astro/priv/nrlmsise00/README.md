# NRLMSISE-00 coefficients

The shared Elixir and Rust table comes from the 01-FEB-02 NRL distribution.
The SHA-256 of the downloaded Fortran file, including its original line
endings, is `cce0420e90781c256bc6705c4cc8056b054812d6308adccb7081bf09af0d44cb`.
[NRL source file](https://map.nrl.navy.mil/map/pub/nrl/NRLMSIS/NRLMSISE-00/NRLMSISE-00.FOR)

To reconstruct `coefficients.txt`, read the DATA initializers in
`BLOCK DATA GTD7BK`. Join fixed-form continuation lines using columns 7–72,
skip comment lines, split the slash-delimited values on commas, and expand
Fortran repetition counts. Retain the decimal values in double precision.
Keep the initializer order within each array, with the first subscript
varying fastest in PDM.

| Output rows in file order | Source arrays in corresponding order |
| --- | --- |
| temperature, helium, oxygen, nitrogen2, boundary_temperature, oxygen2, argon, hydrogen, nitrogen, anomalous_oxygen, gradient | PT, PA, PB, PC, PD, PE, PF, PG, PH, PI, PJ. For each prefix concatenate chunks 1, 2 and 3. |
| temp110, temp100, temp90, temp72, temp55, temp45, temp32, temp20, temp15, temp10, temp0, grad0, grad72, grad32 | PL, PM, PN, PO, PP, PQ, PR, PS, PU, PV, PW, PX, PY, PZ. For each prefix concatenate chunks 1 and 2. |
| pk1, ptm, pdm, pavgm | PK1, PTM, PDM, PAVGM, each as one row. |
