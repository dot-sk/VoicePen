## Purpose

Let users set up VoicePen for local command-line and agent use independently of granting data access.

## ADDED Requirements

### Requirement: Agent tool setup in Settings
VoicePen SHALL expose the local CLI and stdio MCP interface in Agent Access, with independent actions for installing the current app’s command and the shared skill. Neither installation SHALL require or change a permission.

#### Scenario: I1 Discover and install tools
- **WHEN** a user searches Settings for CLI, MCP, PATH or skill setup
- **THEN** the permissions section is discoverable and both tools can be installed without granting access or selecting a client

#### Scenario: I2 Run the command
- **WHEN** the user installs the command and runs `voicepen` with `~/.local/bin` on PATH
- **THEN** the executable launcher in `~/.local/bin/voicepen` runs the installing app’s CLI with the original arguments, including spaces and shell metacharacters, and returns its exit status

#### Scenario: I3 Resolve a missing search path
- **WHEN** the installed command directory is missing from the app’s PATH
- **THEN** Settings identifies the directory and offers a copyable command to add it to the shell’s PATH
- **AND** VoicePen leaves shell profiles unchanged

#### Scenario: I4 Install shared instructions
- **WHEN** a user selects Install Skill or runs `voicepen skill install` without any client name
- **THEN** VoicePen installs the same instructions at `~/.agents/skills/voicepen/SKILL.md` without contacting the running service or configuring any individual assistant
- **AND** previously supported explicit skill install commands continue to work

#### Scenario: I5 Preserve existing files
- **WHEN** the user repeats setup, the destination conflicts with an existing file or link, or writing fails
- **THEN** VoicePen preserves existing files and reports the affected tool’s status, conflict or failure without reporting an unsuccessful install as successful
