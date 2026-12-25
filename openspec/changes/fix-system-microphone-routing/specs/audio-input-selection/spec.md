## ADDED Requirements

### Requirement: Reconcile the microphone after authorization and device changes

VoicePen SHALL reconcile the displayed system input with the current macOS sound input even when a device change notification was missed.

#### Scenario: Permission granted during first launch
- **WHEN** the default input changes between the initial device list and microphone authorization
- **THEN** the system option identifies the current input and the next capture resolves that input without persisting an explicit device

#### Scenario: Settings regain visibility
- **WHEN** VoicePen reactivates, wakes or shows microphone settings after an unreported input change
- **THEN** refresh the system option and device availability while retaining any explicit selection by UID

#### Scenario: An observed change returns to the previous input
- **WHEN** a refresh discovers a new default without a notification and macOS subsequently reports the original input again
- **THEN** show the original input immediately and ignore redundant notifications for the same devices

#### Scenario: The current default precedes device enumeration
- **WHEN** macOS identifies a default input that has not yet appeared in the device list
- **THEN** resolve the system option and new microphone capture from that current input without silently choosing another listed device
