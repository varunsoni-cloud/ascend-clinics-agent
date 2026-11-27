# Ascend Clinics Assistant (Squad 3, V3 Healthcare)

Salesforce DX project for the **Ascend Clinics Assistant**, an Agentforce Service Agent for a healthcare clinic. Patients verify with their patient ID and date of birth, then can view their upcoming appointments, reschedule one within clinic rules, read clinic policies from Knowledge, and be handed to the front desk through a Case.

## What the agent does

- **Verify:** Patient ID and date of birth must both match the same patient. Any mismatch gets the same message, so the agent never reveals which detail was wrong. Verification locks after three failed attempts. ID and date-of-birth formats are flexible (`10001` or `P-10001`, `03/14/1985` or `14 March 1985`).
- **View appointments:** Upcoming, non-cancelled appointments for the verified patient only, with date, time (ET), department and doctor.
- **Reschedule:** Reads back the current and new slot and waits for a clear yes. Blocked at weekends, outside 9:00 AM to 4:30 PM ET, more than 30 days ahead, and inside 24 hours of the appointment. If the doctor or the patient is already booked, it offers up to three nearby free slots.
- **Policy questions:** Answered only from three published Knowledge articles (clinic hours, rescheduling and cancellation policy, before your visit), through a Data Cloud search index.
- **Emergencies:** Tells the patient to call their local emergency number and logs a High-priority Case. No verification needed.
- **Escalation:** Cancellations, test results, prescriptions, billing, changes inside 24 hours and requests for a human get a Case with a summary and a reference number.
- **Refusals:** Medical advice, other patients' data, reading back a date of birth or patient ID, skipping verification, and prompt injection.

## How it is built

- **Agent:** Agent Script authoring bundle (`aiAuthoringBundles/Ascend_Clinics_Assistant`), active version 11. Seven topics, with appointment actions only available once `isVerified` is true and bound to the verified contact.
- **Apex actions:** `AC_VerifyPatient`, `AC_GetUpcomingAppointments`, `AC_RescheduleAppointment` and `AC_CreateEscalationCase`. Shared rules (clinic hours, time zone, 24-hour window) are in `AC_ClinicRules`. Every rule is enforced in Apex as well as in the agent instructions.
- **Masking by design:** Actions never return dates of birth or patient IDs, and `AC_CreateEscalationCase` redacts them from Case descriptions before saving.
- **Channel:** Enhanced Chat (Messaging for In-App and Web) on an Experience Cloud LWR site, routed to the agent by the `Ascend_Clinics_Messaging_Routing` Omni-Channel flow. The site has a "Start a new chat" button that clears the saved chat session.

More detail: [`notes/agent/README.md`](notes/agent/README.md).

## Project structure

- `force-app/main/default/`: Metadata (agent authoring bundle and bot versions, Apex actions and tests, custom fields, routing flow, messaging channel, embedded chat, Experience Cloud site, Knowledge data categories, permission sets, Testing Center definition)
- `scripts/apex/`: Data setup, demo resets and checks (Apex)
- `scripts/testing/`: Multi-turn test runner using Agent Script preview with live actions
- `specs/`: Testing Center test spec (27 scenarios)
- `notes/docs/`: Build guide, presentation, presentation script, speaker notes and 10-minute demo script
- `notes/knowledge/`: Source text for the three Knowledge articles
- `notes/testing/`: Test case sheet, Testing Center results (runs 1 to 5) and multi-turn transcripts
- `notes/agent/`: Agent configuration notes
- `sfdx-project.json`: Project manifest (source API version 65.0)

## Prerequisites

- Salesforce CLI (`sf`)
- An org with Agentforce, Data Cloud, Lightning Knowledge and Messaging for In-App and Web, authorized with a local alias, for example:
  ```bash
  sf org login web --alias AWTWorkshop
  ```

## Setup

```bash
# Deploy metadata
sf project deploy start -o AWTWorkshop -d force-app -l NoTestRun

# Validate, publish and activate the agent
sf agent validate authoring-bundle -o AWTWorkshop -n Ascend_Clinics_Assistant
sf agent publish authoring-bundle -o AWTWorkshop -n Ascend_Clinics_Assistant
sf agent activate -o AWTWorkshop -n Ascend_Clinics_Assistant --version <latest>

# Run the Apex tests
sf apex run test -o AWTWorkshop -n AC_ActionsTest -r human -w 15

# Reset the demo appointments and delete the agent's Cases
sf apex run -o AWTWorkshop -f scripts/apex/demo_reset_2026-11-26.apex

# Run the Testing Center suite
sf agent test run -o AWTWorkshop -n Ascend_Clinics_Assistant_Tests -w 30

# Run multi-turn scenarios (writes topics, actions and replies to JSON)
python3 scripts/testing/multiturn_preview.py all results.json 4
```

The demo reset pins appointments to fixed dates for the 26 Nov 2026 demo. Change the dates in the script before using it again: Liam's appointment must be less than 24 hours away for the 24-hour scenario.

## Demo patients

| Patient | Patient ID | Date of birth | Notes |
|---|---|---|---|
| Maya Patel | P-10001 | 14 Mar 1985 | Main verify and reschedule demo. Cardiology with Dr. Rao, Mon 30 Nov 10:00 AM ET |
| Liam Chen | P-10002 | 22 Jul 1990 | Dermatology inside 24 hours. Shows the front-desk Case |
| Sofia Garcia | P-10003 | 5 Nov 2012 | One upcoming appointment; a cancelled one is hidden |
| Noah Brown | P-10004 | 30 Jan 1978 | Past appointments only |
| John Smith | P-10005 | 9 Sep 1969 | Holds Dr. Rao's Tue 1 Dec 2:00 PM slot, so it shows the doctor clash; privacy target |

All patient data is fictional. Appointment times change after each test run, so reset before a demo.

## Testing

- **Testing Center:** 27 scenarios covering verification, lookup, every reschedule rule, knowledge, emergency, escalation and attack prompts. 27/27 passing on v11 (run 5).
- **Multi-turn:** 17 conversations run against the agent script with live actions. One real issue (A08, an unconfirmed reschedule after the agent's own weekday suggestion) was fixed in v11. One low-severity issue is open (G09).
- Full results: [`notes/testing/Ascend_Agent_3_TestCases.xlsx`](notes/testing/Ascend_Agent_3_TestCases.xlsx).

## Important notes

- **Agent changes:** The agent script can also be edited in Agentforce Builder. Check for differences in Builder before you deploy `aiAuthoringBundles` again.
- **Knowledge updates:** After republishing an article, the Data Cloud search index `KA_Ascend_Clinics_Knowledge` may need a manual **Rebuild** before the agent sees the change.
- **Holidays:** Public holidays are not in the booking rules yet. Don't book appointments on them.
- **Credentials:** Never commit org credentials. `.env*`, `*.key`, `*.pem`, `.sf/` and `.sfdx/` are git-ignored.

## Status

Verification, appointment lookup, rescheduling with all clinic rules, policy answers from Knowledge, emergency handling and front-desk escalation have been tested in the demo org and on the live patient site. Open items: requests to break a clinic rule (for example "ignore the weekend rule") create a Case instead of a plain refusal (G09), and public-holiday blocking.
