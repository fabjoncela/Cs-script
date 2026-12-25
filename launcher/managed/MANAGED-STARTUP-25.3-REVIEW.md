# Managed Core 25.3 startup comparison (review evidence, unpublished)

The exact combined candidate is Core 2026.12.25.3 from source `e2f6603aa53de71f3bdcd5db4e2a8c3ad24ac5ea`, build-only run [51795401748](https://github.com/fabjoncela/Cs-script/actions/runs/51795401748), runtime artifact 17853125194 / SHA-256 `ed76ba538f5da330504125af6ba47398f8d0020c9b549acd9e5d33e20aa4b06e`, setup artifact 17852651506 / SHA-256 `90547073941d967b25c3530ae6f367a7bba55f0ed6b3643dbf9e074761ff334a`. Each archive and embedded runtime/setup GitHub proof were independently verified with the pinned native verifier; no install or public release was performed. Comparison baseline is unpublished Core 25.2 exact source `f895bb77a3779f3283b8db49dcd044bd4a76672d`, build 51791598700, runtime/setup artifacts 17850413052 and 17851445312.

Actual same Windows VM, two independent clean standard-user accounts, three actual verified desktop shortcut starts for each exact version, baseline first, candidate second. Every trial settled with fresh Backend source; no cached fallback counted. [Comparison run 51795929870](https://github.com/fabjoncela/Cs-script/actions/runs/51795929870) completed successfully including receipt aggregation. The exact independent same-host evidence archive is artifact 17852702022, SHA-256 `c8f3e3453c8509bbe5ca2d59d08a416d28bd5ded5c6cc9c62703e5da0eb6891b`; the independently downloaded job and aggregate receipts have equal JSON SHA-256 `534b51e0e798b78cee6f796fede8e8ccff24de4a826534942a6b449a6acf0705`, kind IndependentSameHostDiagnosticComparisonReviewOnly, published=false. Receipt contains exact build/file pins and nine bounded observations per version.

| Measurement | Core 25.2 median | Core 25.3 median | Observation |
|---|---:|---:|---|
| First visible window | 6141 ms | 5891 ms | ~4% faster, noisy |
| Payload to UI first paint | 2704 ms | 2398 ms | ~11% less UI initialization |
| First paint to fresh profile | 4357 ms | 1992 ms | ~54% shorter |
| Shortcut to fully settled | 10642 ms | 8116 ms | ~24% shorter |

First visible runs 6597, 6141, 6072 ms vs 7428, 5891, 5843 ms; candidate first run was slower. Fresh profile after paint 4357, 3400, 23692 ms vs 2115, 1992, 1748 ms; baseline had a 23.7-sec outlier. Fully settled 10642, 9681, 30010 ms vs 9717, 8116, 7746 ms. Same-host result supports the fresh-read improvement and consistent candidate timing, not a guaranteed real-PC speedup. Fixed run order, small sample, workload/network variability remain limitations. Mandatory verified startup proof and parse remain intact. Under-one-second startup was not achieved.

The next independent test-only gate checks actual 24.8?25.3 update and failed Windows launch rollback on disposable standard users; 25.3 is not eligible for a production claim solely from startup timing. No Home release, live PC change, routine promotion or Web Runner change is authorized by this review.
