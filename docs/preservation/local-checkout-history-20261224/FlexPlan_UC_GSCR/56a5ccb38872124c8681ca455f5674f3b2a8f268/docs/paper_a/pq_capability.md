# Paper A P/Q capability for device-method fixtures

The Producer writes a separate hash-identified P/Q sidecar. The Consumer loads it with the expected SHA-256 and the exact registry 128. The DCP/gSCR builder and frozen case inputs do not consume the sidecar. JuMP callers may use the device-region helper in a separate model and must supply terminal P and Q, the online count or status, and the system MVA base.

    using FlexPlan.PaperAPQCapability
    capabilities = load_pq_sidecar(sidecar_path, expected_sha256, registry_128_path)
    add_pq_capability_constraints!(model, p_pu, q_pu, online_count, capabilities[1]; S_base_MVA=100)

Use S_base_MVA=1 for P and Q already in MW and MVAr. A block count must be integer or fixed to an integer. Supply investment and UC linkage outside the helper. For BESS, the device P expression is discharge minus charge on the same AC terminal. The helper adds the mode-specific P interval, the original normalized halfspaces scaled by P-rating and online count, and the rated-S cone scaled independently by S-rating and online count. The model must provide AC nodal balances, V and applicable I/field/controller limits before making a physical AC claim.

## Sources and scope

- Governance commit 224e83143e3d9fa93309e2906f147f15eecdee8b binds contract 127, registry 128, the unchanged generic register 35 and the separate report 126. The full 128 SHA-256 is bed0f5f4101bae7d37a0c407066628802b33197240ebbfb5356a77aef698a47b.
- Recht et al. Table 2 and equations 12–13 supply four generic regions. The v1 and v2 TeX Table 2 environments match exactly, SHA-256 72a062d08b628a1858b540d59cf851f9e4234664b5d88274a398b8e13d4bdb95. The tabulated D upper Q ratio of 0.6 takes precedence over the surrounding prose. [Recht v2, Table 2](https://arxiv.org/html/2604.01771v2#S3.T2)
- Q-Flex Rev. 3, §§2.1–2.6, documents operating and physical dependencies. The BESS apparent-power intersection follows §2.4. VSC is qualified only as a declared AC-terminal fixture. [Q-Flex](https://www.nationalgrid.co.uk/downloads-view-reciteme/626639)
- Paper A battery blocks use separate explicit ratings of 25 MW and 25 MVA. The prototype accepts no replacement of an original polytope with constant Q bounds, no SC assignment to the D curve, no per-corridor Q and no automatic reservoir strength blocks. Devices in the generic API have physical AC status NOT_QUALIFIED.
- See [Paper B/C source availability](paper_b_c_source_availability.md) for the separate reference domains. Original Full37 AC capability and dynamic-controller inputs are still needed.

## Model limit

The F1 and Gate-J predecessor evidence remains bound to the original SHA pair. This module implements device constraints for generic scenarios. It has no real Full37 AC, CPF, dynamic or solver authority. M0, LOCAL, M1, M2 and inverse updates reuse the existing implementations. The AP3 diagnostic delta checks the necessary M1 inverse-order domain, finite W and symmetric, finite E2 inputs. E2 remains noncertifying.
