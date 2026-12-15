> Historical Debug checks are superseded by [standard build verification](../configure-gigaam-streaming/tasks.md).

## 1. Local runtime
- [x] 1.1 Build the isolated Debug runtime and exercise explicit opt-in with a native Swift smoke test.
## 2. Capture and delivery
- [x] 2.1 Implement and test ordered raw and denoised delivery, bounded buffering, overflow and stream failure.
- [x] 2.2 Integrate routing, finalization and batch fallback. Test complete speech, incompatible routes, silence, short recordings and cancellation.
## 3. Verification
- [x] 3.1 Run strict validation, make test and build. Document activation and measurement limits.
- [ ] 3.2 Measure physical release-to-insertion and quality with confirmed references as release evidence.
