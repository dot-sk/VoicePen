## 1. Contract and controls
- [x] 1.1 Specify eligibility, packet independence, tail, isolation and paired evaluation. Run existing controls.
- [x] 1.2 Build a native test driver for eligibility, packets, boundaries, cancellation, reuse and model switching.

## 2. Prototype
- [x] 2.1 Build the isolated verified runtime and implement stream lifecycle, bounded frontend, encoder and continuing RNN-T.
- [x] 2.2 Verify native scenarios including silence, short and long inputs and Nemotron smoke.

## 3. Evidence
- [x] 3.1 Compare traces, tokens, text and batch across contexts. Verify the confirmed-export scorer on a synthetic fixture.
- [x] 3.2 Measure paced cold and warm runs, document limits and validate OpenSpec strictly.
- [ ] 3.3 Score RU, technical RU and EN with golden.py when confirmed exports exist. The available archive27 contains machine drafts only.

[Measured results and limitations](../../../Docs/gigaam-native-streaming.md)
