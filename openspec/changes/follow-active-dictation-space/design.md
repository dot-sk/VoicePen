## Context

The panel currently relies on joining all Spaces and only observes display changes.

## Goals / Non-Goals

Preserve the selected physical display, current caption and keyboard focus. Leave the main window alone.

## Decisions

Use AppKit active Space placement on ordering and observe workspace Space changes. Reorder the existing nonactivating panel without replaying presentation or touching the caption. Stop following immediately when hide is requested.

## Risks / Trade-offs

Synthetic notifications exercise recovery but cannot establish compositor behavior in a real full-screen transition.
