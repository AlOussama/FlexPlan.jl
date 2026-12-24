# Paper B/C source availability

This index refers to the unchanged generic register 35, Git blob 2d66220ccd15891293e1b27285225272cc30a8b5, SHA-256 c635e3186ea207ba0ec74f4a1966349347513a160461199b736ab0d656dd61ec, and priority ledger 28, blob 7fcbc103520626392ee51ecb06b564ede5b63ab6.

| Scope | Existing source | Available subject to source domain | External case inputs |
|---|---|---|---|
| SG benchmark dynamics | COLib Kundur, revision 16d6171513fd1adf900d51a0ec664888d66b274a, synchronous machine table | Inertia, Xd/Xd′/Xd″, open circuit time constants, AVR/PSS, GSU rated on its own base | Full37 machine/controller IDs, actual ratings and complete operating-point and Jacobian data |
| GFM model benchmark | COLib EPRI GFM at revision 16d6171513fd1adf900d51a0ec664888d66b274a, parameters and S_r basis. EPRI 3002021403 is the original model lineage | Filter, controller gains, time constants in given controller modes | Full37 controller correspondence, V/I/Q priority, terminal base and measured current limits |
| SG cross-check | OPAL-RT IEEE9 R0 23.10.2017, Table 1 | Machine benchmark electrical parameters on declared MVA/kV | Asset mapping and status for Full37 |
| Paper C AC / CPF | Recht Table 2 and Q-Flex Rev. 3 §§2.1–2.6, register 128 | Generic device regions with source-specific P/Q and S scope | Full network Q load and V states, limits, taps, PV/PQ/slack mode, startup point, stress trajectory and Schur-domain check |

Compare parameters of the same kind and validity domain before applying the frozen priority COLib, EPRI/OPAL-RT, other primary references, historical values. EPRI and its COLib reproduction share a model lineage. Filter reactance and subtransient reactance do not establish current or reactive capability. A variable-operating-point Jacobian coupled to a Lyapunov matrix generally yields a BMI. This index supplies source availability only.
