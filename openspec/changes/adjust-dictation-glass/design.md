## Context

The glass controls were temporary tuning tools. Captions and statuses share the same surface.

## Decisions

Keep the approved Clear tint and 90% backdrop strength in the shared surface. Preserve the opaque accessibility override. Remove bindings and persistence for the retired controls. Leave any old database rows untouched.

## Risks / Trade-offs

The system material can vary with macOS and backdrop. Existing experimental selections no longer override the shared appearance.
