# Tasks

## 1. Automated coverage

- [x] 1.1 Extend sidebar and app menu tests for both Modes states, destination order, accessible shortcut discovery and routing, About access and Command-comma with open and closed windows. Retain existing navigation, config and window regression coverage for unchanged scenarios in both modified requirements.
- [x] 1.2 Cover all five preference destinations, locating controls, switching pages, immediate persistence and configuration reload using settings tests and focused hosted navigation checks.
- [x] 1.3 Test picker order with available and absent families, retained Whisper selection and unchanged defaults. Cover disclosure behavior, access to actions, warnings and diagnostics with a hosted interaction test.
- [x] 1.4 Test status menu reopening at different elapsed times including over an hour, reminder actions and idle or processing after stop.
- [x] 1.5 Test archive usage for mixed files, excluded files, disabled saving, empty and unreadable directories, units, refresh after changes, limit editing and absence of pruning.

## 2. Implementation

- [x] 2.1 Update sidebar destinations, help, About access and Settings command routing.
- [x] 2.2 Group current preferences into the five destinations while preserving shared bindings and existing entry points.
- [x] 2.3 Prioritize GigaAM and Nemotron in Models and collapse technical metadata.
- [x] 2.4 Display current recording duration when the native menu opens.
- [x] 2.5 Read archive usage asynchronously and show it alongside the limit.

## 3. Verification

- [x] 3.1 Run openspec validate simplify-voicepen-navigation --strict, make test, make build and focused hosted tests.
- [x] 3.2 Review the sidebar, minimum-width settings, Models states and active meeting menu in the app.
