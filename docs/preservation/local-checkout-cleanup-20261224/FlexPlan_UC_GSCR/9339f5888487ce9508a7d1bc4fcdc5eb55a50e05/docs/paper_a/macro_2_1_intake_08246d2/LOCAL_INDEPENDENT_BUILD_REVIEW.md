# Independent LOCAL build review

Disposition: PASS_SCOPED_LOCAL_KERNEL_BUILD. No solver called. This receipt covers the core attach function only.

- Reviewed source sha256: 31A766C27B87F766430DB7B8A2FB9D8B24907942DB9EF45791AED47C48C15E42
- Independent fixture sha256: 6D0AE35D25FAD34EB54CED37AB2AAA0A9BF205EE78724B303AB35F3097FE5BFF
- Julia 1.11.5, --startup-file=no --compiled-modules=existing --project=. docs/paper_a/macro_2_1_intake_08246d2/LOCAL_INDEPENDENT_BUILD_TEST.jl
- Final exit 0. Test result 44/44 in 9.1 s. The first probe misindexed JuMP's triangular cone representation. The recorded fixture uses the correct packed positions.

Both exact routes preserve the passive edge and each affine B diagonal term. Every bus contributes one block and the only added exposure term in each block is its own diagonal -alpha*p at alpha=3. The deliberately unrelated global M provides no coefficients. Zero-exposure buses retain their blocks. Negative alpha is rejected. A symmetric positive offdiagonal is rejected on the G3 route and admissible on direct PSD at the kernel boundary. The physical Full37 builder separately validates the Z domain and affine exposure provenance.

The integrated registered 24 h runner, certificate traversal and native attachment plus original replay are outside this receipt. Existing historical Full37 formulation-name mapping and the historical weekly cert.rows/cert.psd traversal do not support the nested LOCAL blocks.
