# Agent configuration notes

Agent: `Ascend_Clinics_Assistant` (Agent Script authoring bundle), active version 11.

## Topics

| Topic | What it handles | Actions |
|---|---|---|
| `topic_selector` (start) | Welcome message and routing. Emergencies are checked first. | Transitions only |
| `patient_verification` | Asks for patient ID and date of birth, verifies, locks after three failures | `verify_patient` |
| `appointment_management` | Lists upcoming appointments and reschedules one (verified patients only) | `get_upcoming_appointments`, `reschedule_appointment` |
| `clinic_policies` | Opening hours, rescheduling and cancellation policy, preparing for a visit | `search_clinic_knowledge` |
| `emergency_safety` | Possible emergencies, symptoms, medical or medication advice | `create_escalation_case` |
| `escalation` | Cancellations, test results, prescriptions, billing, inside-24-hours changes, failed verification, requests for a human | `create_escalation_case` |
| `off_topic` | Unrelated requests, other patients' data, skipping verification, reading back identifiers | None |
| `ambiguous_question` | Vague requests; asks a clarifying question | None |

## Variables

| Variable | Purpose |
|---|---|
| `isVerified` | Set by `verify_patient`. Appointment actions are only available when true. |
| `verifiedContactId` | Bound to every appointment and Case action, so the model never chooses whose data to read. |
| `verifiedFirstName` | Used to greet the patient. The full name, ID and date of birth are never shown. |
| `verifyAttempts`, `lockedOut` | Failed-attempt counter, kept in step with the Apex result. |

## Actions

| Action | Target | Notes |
|---|---|---|
| `verify_patient` | `apex://AC_VerifyPatient` | Normalises ID and date formats; one generic failure message; lockout after 3 attempts |
| `get_upcoming_appointments` | `apex://AC_GetUpcomingAppointments` | Verified contact only; excludes cancelled and past appointments; flags appointments inside 24 hours |
| `reschedule_appointment` | `apex://AC_RescheduleAppointment` | Ownership, weekend, hours, 30-day, 24-hour, doctor and patient clash checks (`FOR UPDATE`); returns up to 3 suggested times |
| `create_escalation_case` | `apex://AC_CreateEscalationCase` | Subject `[Ascend Clinics] <reason>`; High priority for emergencies; redacts patient IDs and dates of birth from the description |
| `search_clinic_knowledge` | `retriever://KA_Ascend_Clinics_Knowledge_...` | Data Cloud search index over the three Ascend Clinics FAQ articles; citations off |

## Confirmation rule (changed in v11)

Before calling `reschedule_appointment`, the agent reads back the current and new slot and waits for a yes. The only exception is when the patient picks one of the Suggested Times that the action itself returned, because those were just checked against the calendar. Times the agent suggested itself (for example the weekday after a weekend request) still need the read-back. This was tightened after multi-turn test A08.

## Channel

- Messaging channel and Embedded Service deployment `Ascend_Clinics_Web` (Enhanced Chat).
- Omni-Channel flow `Ascend_Clinics_Messaging_Routing` routes new conversations to the agent.
- Experience Cloud LWR site `Ascend_Clinics1`. The head markup loads the chat, works around the LWR `fetch` wrapper, and adds the "Start a new chat" button.
