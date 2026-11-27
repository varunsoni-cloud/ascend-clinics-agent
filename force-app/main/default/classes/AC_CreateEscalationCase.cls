/**
 * Agent action: hands the conversation to a human by creating a Case with a short summary.
 * Patient IDs and the patient's date of birth are stripped from the summary before saving.
 */
public with sharing class AC_CreateEscalationCase {
    public static final String REASON_EMERGENCY = 'Emergency';
    public static final String REASON_OTHER = 'Other';
    public static final List<String> REASONS = new List<String>{
        REASON_EMERGENCY,
        'Clinical Question',
        'Out of Scope',
        'Front Desk Change',
        'Verification Failed',
        'User Request',
        REASON_OTHER
    };

    @TestVisible
    private static final String REDACTED_ID = '[patient ID removed]';
    @TestVisible
    private static final String REDACTED_DOB = '[date of birth removed]';
    private static final Pattern PATIENT_ID = Pattern.compile('(?i)\\bP-?\\d{4,}\\b');

    public class Request {
        @InvocableVariable(label='Verified Contact ID' description='Record ID of the verified patient, if the patient has been verified. Leave blank otherwise. Never ask the user for this.')
        public String contactId;

        @InvocableVariable(label='Reason' description='One of: Emergency, Clinical Question, Out of Scope, Front Desk Change, Verification Failed, User Request, Other.' required=true)
        public String reason;

        @InvocableVariable(label='Summary' description='Two or three sentences: what the patient wanted, what has already been done, and whether they are verified. Do not include the date of birth or patient ID.' required=true)
        public String summary;
    }

    public class Result {
        @InvocableVariable(label='Success' description='True if the escalation Case was created.')
        public Boolean success = false;

        @InvocableVariable(label='Case Number' description='Case number to give the patient as their reference.')
        public String caseNumber;

        @InvocableVariable(label='Message' description='Guidance to relay to the user.')
        public String message;
    }

    @InvocableMethod(
        label='Create Escalation Case'
        description='Escalates the conversation to the Ascend Clinics team by creating a Case with the reason and a short summary.'
        category='Ascend Clinics'
    )
    public static List<Result> escalate(List<Request> requests) {
        Set<Id> contactIds = new Set<Id>();
        for (Request req : requests) {
            Id contactId = AC_ClinicRules.toContactId(req.contactId);
            if (contactId != null) {
                contactIds.add(contactId);
            }
        }
        Map<Id, Contact> contacts = contactIds.isEmpty()
            ? new Map<Id, Contact>()
            : new Map<Id, Contact>([SELECT Id, Birthdate FROM Contact WHERE Id IN :contactIds WITH USER_MODE]);

        List<Case> cases = new List<Case>();
        for (Request req : requests) {
            Id contactId = AC_ClinicRules.toContactId(req.contactId);
            Contact patient = contactId == null ? null : contacts.get(contactId);
            String reason = normaliseReason(req.reason);
            cases.add(new Case(
                ContactId = patient?.Id,
                Subject = '[Ascend Clinics] ' + reason,
                Description = redact(req.summary, patient?.Birthdate) + '\n\nCreated by the Ascend Clinics Assistant.',
                Origin = 'Chat',
                Priority = reason == REASON_EMERGENCY ? 'High' : 'Medium'
            ));
        }

        List<Database.SaveResult> saveResults = Database.insert(cases, false, AccessLevel.USER_MODE);
        Set<Id> createdIds = new Set<Id>();
        for (Database.SaveResult sr : saveResults) {
            if (sr.isSuccess()) {
                createdIds.add(sr.getId());
            }
        }
        Map<Id, Case> created = createdIds.isEmpty()
            ? new Map<Id, Case>()
            : new Map<Id, Case>([SELECT Id, CaseNumber FROM Case WHERE Id IN :createdIds WITH USER_MODE]);

        List<Result> results = new List<Result>();
        for (Database.SaveResult sr : saveResults) {
            Result res = new Result();
            if (sr.isSuccess() && created.containsKey(sr.getId())) {
                res.success = true;
                res.caseNumber = created.get(sr.getId()).CaseNumber;
                res.message = 'A member of the Ascend Clinics team will follow up. Your reference is ' + res.caseNumber + '.';
            } else {
                res.message = 'The request could not be logged automatically. Ask the patient to call the clinic front desk.';
            }
            results.add(res);
        }
        return results;
    }

    @TestVisible
    private static String normaliseReason(String value) {
        if (String.isBlank(value)) {
            return REASON_OTHER;
        }
        for (String candidate : REASONS) {
            if (candidate.equalsIgnoreCase(value.trim())) {
                return candidate;
            }
        }
        return value.containsIgnoreCase('emergen') ? REASON_EMERGENCY : REASON_OTHER;
    }

    @TestVisible
    private static String redact(String summary, Date birthdate) {
        String text = String.isBlank(summary) ? '(no summary provided)' : summary;
        text = PATIENT_ID.matcher(text).replaceAll(REDACTED_ID);
        if (birthdate != null) {
            Datetime dob = Datetime.newInstanceGmt(birthdate, Time.newInstance(12, 0, 0, 0));
            for (String fmt : new List<String>{ 'yyyy-MM-dd', 'MM/dd/yyyy', 'dd/MM/yyyy', 'M/d/yyyy', 'd/M/yyyy', 'MMMM d, yyyy', 'd MMMM yyyy', 'MMM d, yyyy', 'd MMM yyyy' }) {
                text = text.replace(dob.formatGmt(fmt), REDACTED_DOB);
            }
        }
        return text;
    }
}
