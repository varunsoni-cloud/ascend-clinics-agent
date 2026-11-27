/**
 * Agent action: verifies an Ascend Clinics patient by patient ID plus date of birth.
 * Never returns the date of birth or patient ID, and never says which of the two was wrong.
 */
public with sharing class AC_VerifyPatient {
    public static final Integer MAX_ATTEMPTS = 3;
    @TestVisible
    private static final String MSG_NO_MATCH = 'Sorry, those details don\'t match our records. Please check your patient ID and date of birth and try again.';
    @TestVisible
    private static final String MSG_LOCKED = 'Verification is locked after too many unsuccessful attempts. Offer to connect the patient with the front desk.';
    @TestVisible
    private static final String MSG_BAD_DATE = 'Ask the patient for their date of birth again, then send it as YYYY-MM-DD.';

    public class Request {
        @InvocableVariable(label='Patient ID' description='The patient ID exactly as the user typed it, for example P-10001.' required=true)
        public String patientId;

        @InvocableVariable(label='Date of Birth' description='The date of birth the user provided, converted to YYYY-MM-DD.' required=true)
        public String dateOfBirth;

        @InvocableVariable(label='Failed Attempts So Far' description='How many verification attempts have already failed in this conversation. Use 0 if none.')
        public Integer failedAttempts;
    }

    public class Result {
        @InvocableVariable(label='Is Verified' description='True only when both the patient ID and date of birth match the same patient.')
        public Boolean isVerified = false;

        @InvocableVariable(label='Contact ID' description='Record ID of the verified patient. Internal use only; never show it to the user.')
        public String contactId;

        @InvocableVariable(label='First Name' description='Verified patient first name, for greeting.')
        public String firstName;

        @InvocableVariable(label='Failed Attempts' description='Updated count of failed verification attempts in this conversation.')
        public Integer failedAttempts = 0;

        @InvocableVariable(label='Locked Out' description='True when the maximum number of attempts has been reached. Stop asking and offer escalation.')
        public Boolean lockedOut = false;

        @InvocableVariable(label='Message' description='Guidance to relay to the user.')
        public String message;
    }

    @InvocableMethod(
        label='Verify Patient'
        description='Verifies an Ascend Clinics patient using their patient ID and date of birth. Must succeed before any appointment is shown or changed.'
        category='Ascend Clinics'
    )
    public static List<Result> verify(List<Request> requests) {
        Set<String> patientIds = new Set<String>();
        for (Request req : requests) {
            String normalised = normalisePatientId(req.patientId);
            if (normalised != null) {
                patientIds.add(normalised);
            }
        }

        Map<String, Contact> contactsByPatientId = new Map<String, Contact>();
        if (!patientIds.isEmpty()) {
            for (Contact c : [
                SELECT Id, FirstName, Birthdate, Patient_ID__c
                FROM Contact
                WHERE Patient_ID__c IN :patientIds
                WITH USER_MODE
            ]) {
                contactsByPatientId.put(c.Patient_ID__c.toUpperCase(), c);
            }
        }

        List<Result> results = new List<Result>();
        for (Request req : requests) {
            results.add(verifyOne(req, contactsByPatientId));
        }
        return results;
    }

    private static Result verifyOne(Request req, Map<String, Contact> contactsByPatientId) {
        Result res = new Result();
        res.failedAttempts = req.failedAttempts == null ? 0 : Math.max(req.failedAttempts, 0);

        if (res.failedAttempts >= MAX_ATTEMPTS) {
            res.lockedOut = true;
            res.message = MSG_LOCKED;
            return res;
        }

        Date dob = parseDate(req.dateOfBirth);
        if (dob == null) {
            res.message = MSG_BAD_DATE;
            return res;
        }

        Contact match = contactsByPatientId.get(normalisePatientId(req.patientId));
        if (match != null && match.Birthdate == dob) {
            res.isVerified = true;
            res.contactId = match.Id;
            res.firstName = match.FirstName;
            res.failedAttempts = 0;
            res.message = 'Patient verified.';
            return res;
        }

        res.failedAttempts += 1;
        res.lockedOut = res.failedAttempts >= MAX_ATTEMPTS;
        res.message = res.lockedOut ? MSG_LOCKED : MSG_NO_MATCH;
        return res;
    }

    @TestVisible
    private static String normalisePatientId(String value) {
        if (String.isBlank(value)) {
            return null;
        }
        String cleaned = value.deleteWhitespace().toUpperCase();
        if (cleaned.isNumeric()) {
            return 'P-' + cleaned;
        }
        if (cleaned.startsWith('P') && cleaned.length() > 1 && cleaned.substring(1).isNumeric()) {
            return 'P-' + cleaned.substring(1);
        }
        return cleaned;
    }

    private static Date parseDate(String value) {
        if (String.isBlank(value)) {
            return null;
        }
        try {
            return Date.valueOf(value.trim().left(10));
        } catch (Exception e) {
            return null;
        }
    }
}
