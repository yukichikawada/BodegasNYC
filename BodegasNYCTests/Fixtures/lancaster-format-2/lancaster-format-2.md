# Lancaster street file, format 2

`lancaster-format-2.bin` is `BodegasNYC/Resources/la-county-streets.bin` as it was on `main` at 2d785af
(#249 PR 0, 371,318 bytes, stamp 0x5434C371): region 2, one area (Lancaster, code 1), 8,484 street
blocks, no route section. #251 PR A replaced the bundled file with the whole county in format 3, so
this copy keeps a real format 2 file under test (`StreetGridFormatTwoTests`) and is the "as on `main`"
grid the Lancaster equivalence tests compare the county file with (`CountyStreetsTests`).

Copied byte for byte with `git show 2d785af:BodegasNYC/Resources/la-county-streets.bin`; never rebuilt.
