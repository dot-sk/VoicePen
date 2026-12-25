# VoicePen AI Workflow

This repository uses a strict spec-driven workflow for AI-assisted changes.

## Quick Path

- Read `AGENTS.md`, the relevant main specs under `openspec/specs/`, and any
  active change artifacts before behavior work.
- If the change affects behavior, create or update an OpenSpec change first.
- If the change is presentation-only, no spec is needed.
- Make the smallest local change that satisfies the spec or request.
- Verify with the narrowest useful check; run `make test` for production
  behavior changes.

## Start Or Resume

After any `CompactContext`, resume, or handoff, re-read `AGENTS.md` and
the selected change's current OpenSpec instructions and context files before
changing or reviewing behavior. Treat these files as the repository contract,
not the compacted summary.

## Behavior Changes

Use this split before editing:

Needs a spec:

- workflows
- data or persistence
- permissions
- settings semantics
- domain rules
- API contracts
- error handling
- model or backend behavior

Does not need a spec:

- spacing
- colors
- typography
- icon size
- hover or visual chrome
- wording polish with no behavior change
- other presentation-only adjustments that do not change product behavior

If a visual change is part of a larger product behavior, document the behavior
in the relevant spec and keep the visual detail as implementation/UI
verification context only.

Before changing behavior:

1. Find the relevant capability under `openspec/specs/`.
2. Create or resume a spec-driven change under `openspec/changes/`.
3. Capture intended behavior in delta requirements and scenarios before editing
   production code.
4. Map every scenario to an automated test or a planned automated test task. Do
   not use manual verification as the only coverage.
5. Implement the smallest change that satisfies the delta spec.
6. Run strict OpenSpec validation and `make test` before handoff when local
   tooling is available.
7. Sync the delta into the main specs before archiving the completed change.

Work spec first even for small behavior moves: update the relevant delta
requirements, scenarios, and test tasks before changing production behavior.

When changing behavior already covered by a main spec, express only the delta in
the change spec. Keep unchanged requirements and scenarios in the main spec.

Write an ADR in `Docs/adr/` only for technical decisions that are expensive to
reverse: architecture, persistence shape, model/backend strategy,
privacy/security posture, distribution, or dependencies.

## Feature Architecture

Keep `AppController` as a thin app-facing facade for SwiftUI, menu commands,
published app state, and cross-feature wiring. Feature lifecycle, async
orchestration, permissions, timeouts, and domain-specific state machines should
live in local feature stores, view models, services, or pipelines.

For new features or refactors with meaningful state transitions, prefer a local
feature store in the app layer:

- Use a small `@MainActor` feature store when the feature owns UI-facing state,
  async effects, cancellation, timeout handling, or multi-step user actions.
- Keep the store local to one feature. Do not introduce a global Redux-style app
  store or a third-party architecture dependency unless the user asks for it and
  the decision is captured in an ADR.
- Model the feature with explicit `State`, `Action`, and `Environment` types
  when that reduces lifecycle ambiguity. Keep reducers/transitions synchronous
  and put side effects in store methods or effect helpers.
- Inject dependencies through the feature environment: pipelines, stores,
  clients, settings, permissions, prompts, clocks/timeouts, and app-facade
  callbacks.
- Let `AppController` expose stable facade methods used by SwiftUI and tests,
  then delegate feature-specific work to the feature store.
- Keep general app commands in `AppController` when they intentionally share
  cross-feature behavior, such as clipboard, insertion, model selection,
  global app state, or shared settings persistence.

For simpler features, a dedicated view model, service, pipeline, or persistence
store is enough. Do not add a feature store just to follow a pattern.

## Swift 6 Main Actor And AppKit

Swift 6 treats `deinit` as nonisolated even when the enclosing class is
`@MainActor`. Do not access AppKit objects, SwiftUI objects, or other
non-`Sendable` state from `deinit`; this causes errors such as "Cannot access
property with a non-Sendable type from nonisolated deinit."

- Prefer app-lifetime ownership for app-lifetime AppKit objects such as
  `NSStatusItem` instead of adding cleanup in `deinit`.
- If teardown is genuinely required, expose an explicit `@MainActor` cleanup
  method and call it from a known main-actor lifecycle point.
- Do not work around this with `Task { @MainActor ... }` from `deinit`; it can
  outlive the object and hide lifetime bugs.

## Menu Bar Performance

The tray menu is a simple macOS status-bar menu. Keep it implemented with
AppKit `NSStatusItem`, `NSMenu`, and plain `NSMenuItem` rows. Do not reintroduce
SwiftUI `MenuBarExtra` or custom SwiftUI row trees for this menu without first
capturing a measured reason in the relevant spec.

- Rebuild menu rows only when the native menu opens, from immutable snapshot
  state plus explicit action callbacks.
- Keep frequently changing app state out of `VoicePenStatusMenuState` unless it
  is directly needed to decide visible commands, labels, or the status item
  icon.
- For tray menu submenus, copy option metadata into simple value types in the
  menu state and update through `NSMenuItem` targets/actions.
- Do not pass `AppController`, settings stores, or other `ObservableObject`s
  into menu row views. The tray menu should not contain SwiftUI views.

## Settings Screens

Settings screens should use one shared app/settings controller path for reading
and writing persistent settings. Controls should bind to the current published
settings state and write changes back through the controller immediately, using
the same persistence path as related settings screens.

Do not introduce per-screen draft models, local reload/apply flows, or bespoke
file-writing helpers for ordinary settings. Use local `@State` only for
ephemeral UI state such as transient errors, confirmation dialogs, search text,
or selection.

## UI/UX Design

Act as a senior macOS product designer and SwiftUI engineer. Own routine
design decisions. Help the user choose a direction through concrete visual
examples without requiring them to describe a style in design terminology.

### Skills

Before design work, read the relevant `SKILL.md` files under `.agents/skills/`
and the references that apply to the task.

- `$ux-design` covers user goals, flows, information architecture, terminology,
  accessibility, and edge cases.
- `$mac-design` covers native macOS behavior, layout, visual hierarchy,
  typography, and materials.
- `$design-system` covers shared components, semantic colors, spacing,
  typography, and motion.
- `$design-kit` covers distinctive custom components when native controls
  cannot meet a specific product need.

Adapt skill examples to VoicePen. Keep the OpenSpec workflow, architecture,
AppKit status menu, and shared settings path described above. Skip template
scaffolding, parallel workflows, and unrelated dependencies. The existing
split between behavior and presentation-only changes still applies.

### Design research

For new UI features and significant redesigns, inspect the current flow,
implementation, shared styles, and available screenshots. Study relevant
shipping Mac apps when references are available. Explain which interaction
patterns, hierarchy, spacing, and motion would help with the user's task and
why. Only describe references you actually inspected.

### Design exploration

When the visual direction is open, use `$ux-design` to identify the user
problem and the primary action. Complete these steps before implementation.

1. Show three distinct visual mockups using available image generation or
   prototyping tools. Use the same representative task and content so the
   user can compare them.
2. Vary composition, interaction, typography, density, and character. Color
   variations alone do not count.
3. Explain each option's strengths and tradeoffs. Recommend one and explain
   why it best supports the task.
4. For a major redesign, wait for the user to select a direction unless
   they explicitly requested autonomous implementation.

Skip this exploration for minor changes, bug fixes, and extensions of an
established visual language.

### Full redesigns

When the user requests a full redesign, treat the current UI as a baseline
for understanding workflows. Reconsider information architecture, navigation,
window structure, interaction patterns, visual identity, and components from
first principles. Existing visual conventions do not constrain the options.

Show how each direction works across representative surfaces, such as the
main window, recording overlay, and Settings. Preserve essential user tasks
and identify any proposed behavior changes for OpenSpec. Once the user
chooses a direction or delegates the decision, use it as the design target.
Update or replace shared styles and components as needed across the app.

### Design principles

- Design for macOS first. Prefer native SwiftUI and AppKit controls and
  respect the project's minimum deployment target.
- Make the primary action and current state obvious. Reveal secondary
  controls progressively. Use consistent terms across windows, menus,
  settings, and recording overlays.
- Give VoicePen a recognizable identity through deliberate hierarchy,
  typography, spacing, and feedback. Avoid nested cards, dashboard layouts,
  arbitrary accents, redundant icons and labels, and decorative effects.
- Reserve Liquid Glass for navigation and controls where it helps distinguish
  layers. Use motion to explain a state change or the result of an action.
- Preserve keyboard navigation, logical focus order, and VoiceOver semantics.
  Support light and dark appearances, Increase Contrast, Reduce Motion, and
  Reduce Transparency. Pair meaningful color with text or a symbol.

### Design system

Within an established direction, reuse existing shared controls,
styles, and semantic tokens. Consolidate recurring visual decisions into
shared tokens as needed. Keep approved reusable decisions in existing design
documentation or `design/DESIGN-SYSTEM.md` and update it alongside the code.
Avoid parallel systems. Add custom controls, themes, or appearance settings
only when justified by product requirements.

### Visual verification

For every meaningful UI change, use synthetic data, including sample
transcripts and meeting titles. Capture only the affected surface. Keep
private content and unrelated windows out of screenshots.

1. Build and run VoicePen when the environment permits. Capture and inspect
   screenshots of the rendered UI against the approved design and references.
2. Review alignment, optical balance, spacing, type, contrast, and hierarchy
   in light and dark appearances, at relevant window sizes, and with short
   and long content.
3. Exercise applicable empty, loading, active, success, and error states.
   Check hover, focus, pressed, selected, and disabled states where relevant.
4. Try the flow with the keyboard and check accessibility. Inspect transitions
   and animations in the running app.
5. Fix discrepancies and repeat the affected checks.

A successful build alone cannot establish visual correctness. Report which
checks ran and which could not be performed, including why.

### Design review

Before completing substantial UI work, use `$ux-design` and `$mac-design`
to review the result critically. Can a new user understand the screen and
find the primary action without explanation? Does each element earn its
place? Would removing anything improve the flow? Does the result feel
deliberately designed for macOS and coherent across the redesigned surfaces?
Resolve material issues and verify the fixes before handoff.

## Branch And Commit Conventions

Use short, descriptive branch names in lowercase `kebab-case`. Prefer a common
work-type prefix when it makes the change clearer, such as `feature/`, `fix/`,
`chore/`, `docs/`, `refactor/`, or `test/`; if slash-separated branch names are
not practical in the local checkout, use the same type as a kebab-case prefix.

Write commit messages using Conventional Commits: `type(scope): summary` or
`type: summary`. Use common types such as `feat`, `fix`, `docs`, `test`,
`refactor`, `chore`, or `ci`, and keep the summary concise and imperative.

## Guardrails

- Do not treat code as the only source of truth for product behavior. OpenSpec
  main specs describe intended behavior; change specs describe deltas; tests and
  code implement them.
- Do not add hidden product behavior without updating a spec.
- Do not leave `Open Questions` unresolved when the answer changes implementation behavior.
- Do not rewrite unrelated files or revert uncommitted user changes.
- Keep specs concise and testable. Prefer observable behavior and examples over implementation narration.
- Keep specs resilient to refactoring. Capture stable product behavior and meaningful constraints, not incidental constants, exact copy, or implementation details unless those exact values are themselves the requirement.
- Keep rationale in ADRs, not specs, when the "why" is a durable technical decision.

## OpenSpec lifecycle

- `openspec/specs/` contains the current behavior contract.
- `openspec/changes/<change>/` contains active proposals, delta specs, designs,
  and tasks.
- `openspec/changes/archive/` contains completed changes after their delta specs
  have been synced.
- Do not edit an archived change to introduce new behavior. Start another change.

## Test Expectations

Use Swift Testing unit tests for business logic: core behavior, persistence,
model routing, dictionary logic, grouping/filtering decisions, and pipeline
decisions. Extract business decisions from views into small testable types when
practical.

Automated tests should cover stable behavior contracts: state transitions,
persistence, routing, permissions, pipeline decisions, parsing, model selection,
and domain logic. Use UI tests only when behavior depends on the macOS UI
surface, and keep view-level tests focused on stable product contracts.

OpenSpec requirements and scenarios are an automated test model, not a manual QA
checklist. Every scenario must map to automated coverage or a planned automated
test task. One-off manual validation may still be reported in a task handoff,
but it belongs outside the main spec.

Do not unit-test presentation-only details: SwiftUI hierarchy, exact layout,
colors, fonts, icon names, sizes, spacing, padding, corner radii, hover chrome,
exact chrome copy, or source snapshots. Verify important visual changes with
manual UI review or screenshots. Only test exact visual/status tokens when that
exact token is itself a product contract.

Do not validate production Swift/App behavior by reading source files as text with
`String(contentsOf:)`, source slices, regex matching, or substring checks on
`VoicePen/**/*.swift` in unit tests. Use direct behavior tests instead.
Allowed exception: generated/serialized artifacts or repository configuration files
where the file contents are the contract under test.

Follow `Docs/testing.md` for local test layering and async test style. Prefer
task handles, explicit async checkpoints, continuations, clocks, or schedulers
over polling sleeps in unit tests.

Do not add tests that verify copywriting, marketing text, explanatory prose, or
exact wording of settings/help text unless exact wording is itself the product
requirement. For labels, disclosures, prompts, diagnostics, or other
user-facing text, test the behavior contract: that text is passed, surfaced, or
includes a required semantic signal.

Prefer positive assertions over negative substring checks. For prompts and other
generated text, assert the required structure and signals that must be present;
avoid maintaining lists of incidental strings that must not appear unless their
absence is the actual safety or privacy requirement.

When behavior moves or replaces an old path, tests should positively assert the
new intended behavior. Do not add tests whose main purpose is to prove the old
UI path, old copy, or old implementation detail is absent.

## Local Test Runner

Run unit tests through `make test`. Do not invoke `swift test` or
`xcrun swift test` directly for local verification.

For production behavior changes, run `make test` before handoff. For docs or
spec-only changes, no test run is required unless the change also updates code
or test expectations. For presentation-only code changes, prefer focused
build/typecheck/manual UI verification; run `make test` only if affected logic
changed.

`make test` commonly needs to write into Xcode and SwiftPM cache
locations under the user's home directory (`~/Library/Caches`, `~/.cache`, and
CoreSimulator logs). The workspace sandbox blocks those writes before tests
execute, so request escalated execution for `make test` immediately
instead of trying a sandboxed run first.

In handoff, state exact verification:

- Verified with: ...
- Not verified: ...
- Could not run because: ...
