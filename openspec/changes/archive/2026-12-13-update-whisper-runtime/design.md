# Design

## Context

The stable v1.9.6 release contains no binary assets. Its release notes point to b5907, whose source commit is 5eaee0cc9024eb9e9a99469199920c8b7f5cb9ec. Stable v1.9.6 is 96ec4d9823e9d0211944172da35f9f29134af990.

## Decisions

Use the official b5907 XCFramework, preserving the existing binary distribution approach. The sole subsequent stable commit changes the CMake math-library condition and does not change runtime source. Document both commits and the actual native version. Verify the archive against the published GitHub SHA-256.

## Risks / Trade-offs

The binary precedes the stable tag by one build-system commit. Existing native tests cover model reuse, Metal encoder/decoder execution, timestamps, confidence, and coexistence with GigaAM. Performance evaluation runs separately on identical inputs before publication.
