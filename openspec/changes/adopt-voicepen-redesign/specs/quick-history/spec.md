# Spec Delta

## Purpose

Recall saved dictation text in the application where the user is working.

## ADDED Requirements

### Requirement: Recall recent dictations

VoicePen SHALL offer searchable recent dictations through a global shortcut independent of the main window.

#### Scenario: Q1 Recall
- **WHEN** the shortcut is invoked from another application
- **THEN** present recent dictations newest first, support filtering, empty results and arrow selection, and leave the main window closed if closed

#### Scenario: Q2 Insert safely
- **WHEN** Return is pressed on a result
- **THEN** restore and verify the original editable target before inserting final text once, offering copy on target loss or denied insertion without typing into another field

#### Scenario: Q3 Copy or dismiss
- **WHEN** Command-C or Escape is pressed
- **THEN** copy selected result text for Command-C only, dismiss and restore focus without insertion

#### Scenario: Q4 Unavailable
- **WHEN** registration fails or selected text becomes unavailable
- **THEN** surface the conflict or unavailable result without replacing another shortcut or inserting stale text
