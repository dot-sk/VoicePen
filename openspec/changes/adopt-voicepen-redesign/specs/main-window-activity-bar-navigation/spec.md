# Spec Delta

## MODIFIED Requirements

### Requirement: Main Window Icon Sidebar Navigation

VoicePen SHALL provide a single floating icon sidebar with accessible navigation, visible selection and persistent Meeting status.

#### Scenario: Main window opens

- **WHEN** the main window opens
- **THEN** VoicePen shall show one fixed-width floating glass sidebar island with icon-only section controls.

#### Scenario: Sidebar island

- **WHEN** this capability applies
- **THEN** The sidebar island shall float with inset margins from the top, leading, and bottom window edges and use rounded corners on all sides.

#### Scenario: Native traffic lights

- **WHEN** this capability applies
- **THEN** Native traffic lights shall remain visible, clickable, and visually inside the sidebar glass island after AppKit layout repositioning.

#### Scenario: Sidebar icon content

- **WHEN** this capability applies
- **THEN** Sidebar icon content shall start below the traffic-light zone and shall not overlap native traffic lights.

#### Scenario: Shall not render fake traffic lights, traffic-light cutouts, or a separate empty titlebar strip

- **WHEN** this capability applies
- **THEN** VoicePen shall not render fake traffic lights, traffic-light cutouts, or a separate empty titlebar strip above the sidebar.

#### Scenario: Home is selected

- **WHEN** Home is selected
- **THEN** VoicePen shall show the current app status as readable text.

#### Scenario: User selects a sidebar icon

- **WHEN** the user selects a sidebar icon
- **THEN** VoicePen shall show the matching section detail.

#### Scenario: Modes feature flag is disabled

- **WHEN** the Modes feature flag is disabled
- **THEN** VoicePen shall omit the Modes icon from the sidebar.

#### Scenario: Shall not show an AI icon or AI settings section in the main window

- **WHEN** this capability applies
- **THEN** VoicePen shall not show an AI icon or AI settings section in the main window.

#### Scenario: Permission controls are available

- **WHEN** permission controls are available
- **THEN** VoicePen shall show them inside Settings instead of adding a separate Permissions sidebar icon.

#### Scenario: Meeting recording or processing shows the persistent meeting panel

- **WHEN** Meeting recording or processing shows the persistent meeting panel
- **THEN** the Meetings icon shall use the current menu bar status icon.

#### Scenario: Sidebar icons

- **WHEN** this capability applies
- **THEN** Sidebar icons shall expose section names to assistive technologies and hover help without rendering section names in the strip. Hover help shall include the assigned navigation shortcut when available.

#### Scenario: Sidebar hover and selected-state feedback

- **WHEN** this capability applies
- **THEN** Sidebar hover and selected-state feedback shall remain responsive while Home is selected; Home dashboard layout and chart preparation shall not require duplicate heavy dashboard trees during ordinary hover updates.

#### Scenario: Main window

- **WHEN** this capability applies
- **THEN** The main window shall keep native close, minimize, zoom, dragging, fullscreen, accessibility, hover, active, and inactive window behavior.

#### Scenario: Main window is focused

- **WHEN** the main window is focused
- **THEN** Command-1 shall navigate to Home, Command-2 shall navigate to Meetings, and Command-3 shall navigate to Dictations (the existing Sessions history).

#### Scenario: Persistent meeting recording panel

- **WHEN** this capability applies
- **THEN** The persistent meeting control shall remain accessible in the upper right across sections and follow the meeting indicator contract outside the window.

## ADDED Requirements

### Requirement: Activity navigation and keyboard commands

VoicePen SHALL keep one searchable settings surface and expose available app actions through keyboard navigation.

#### Scenario: N1 Resume work
- **WHEN** the window opens without a specific route
- **THEN** show Activity on first open and restore the last available destination on subsequent opens in this session, falling back to Activity when unavailable

#### Scenario: N2 Search settings
- **WHEN** Command-comma is invoked
- **THEN** focus search on the single grouped settings page, filter matching groups or controls, handle empty results and restore all rows when cleared without losing edits

#### Scenario: N3 Run a command
- **WHEN** Command-K opens the palette
- **THEN** filter available actions, models, dictionary and settings destinations by name, support arrow selection, run once on Return, and dismiss on Escape without side effects

#### Scenario: N4 Discover actions
- **WHEN** an assigned action or relative date is inspected
- **THEN** expose its active shortcut or exact local date and time in help and to assistive technology

#### Scenario: N5 Inspect Listik
- **WHEN** the user activates the mascot or the About command
- **THEN** show About with interactive pose previews without changing capture or taking audio input
