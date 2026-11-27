/**
 * Agent action: lists the verified patient's upcoming Scheduled or Rescheduled appointments.
 * The contact ID must come from the verified-patient variable, never from user input.
 */
public with sharing class AC_GetUpcomingAppointments {
    private static final Integer MAX_RESULTS = 20;

    public class Request {
        @InvocableVariable(label='Verified Contact ID' description='Record ID of the verified patient, taken from the Verify Patient result. Never ask the user for this.' required=true)
        public String contactId;
    }

    public class Result {
        @InvocableVariable(label='Success' description='False if the request could not be processed.')
        public Boolean success = false;

        @InvocableVariable(label='Appointment Count' description='Number of upcoming appointments found.')
        public Integer appointmentCount = 0;

        @InvocableVariable(label='Appointments' description='One line per upcoming appointment: reference, date and time, department, doctor, status, and whether it is inside the 24-hour notice window.')
        public String appointments;

        @InvocableVariable(label='Message' description='Guidance to relay to the user.')
        public String message;
    }

    @InvocableMethod(
        label='Get Upcoming Appointments'
        description='Returns the verified patient\'s upcoming Ascend Clinics appointments with date, time, department, doctor and status.'
        category='Ascend Clinics'
    )
    public static List<Result> getUpcoming(List<Request> requests) {
        Set<Id> contactIds = new Set<Id>();
        for (Request req : requests) {
            Id contactId = AC_ClinicRules.toContactId(req.contactId);
            if (contactId != null) {
                contactIds.add(contactId);
            }
        }

        Map<Id, List<SDO_Service_Appointment__c>> byContact = new Map<Id, List<SDO_Service_Appointment__c>>();
        if (!contactIds.isEmpty()) {
            Datetime now = Datetime.now();
            Set<String> activeStatuses = AC_ClinicRules.ACTIVE_STATUSES;
            for (SDO_Service_Appointment__c appt : [
                SELECT Id, External_ID__c, Appointment_Time__c, Department__c, Doctor_Account__r.Name, Status__c, Contact__c
                FROM SDO_Service_Appointment__c
                WHERE Contact__c IN :contactIds AND Appointment_Time__c > :now AND Status__c IN :activeStatuses
                WITH USER_MODE
                ORDER BY Appointment_Time__c ASC
                LIMIT 1000
            ]) {
                if (!byContact.containsKey(appt.Contact__c)) {
                    byContact.put(appt.Contact__c, new List<SDO_Service_Appointment__c>());
                }
                List<SDO_Service_Appointment__c> forContact = byContact.get(appt.Contact__c);
                if (forContact.size() < MAX_RESULTS) {
                    forContact.add(appt);
                }
            }
        }

        List<Result> results = new List<Result>();
        for (Request req : requests) {
            Result res = new Result();
            Id contactId = AC_ClinicRules.toContactId(req.contactId);
            if (contactId == null) {
                res.message = 'The patient is not verified. Verify the patient before looking up appointments.';
                results.add(res);
                continue;
            }
            List<SDO_Service_Appointment__c> appts = byContact.containsKey(contactId)
                ? byContact.get(contactId)
                : new List<SDO_Service_Appointment__c>();
            res.success = true;
            res.appointmentCount = appts.size();
            if (appts.isEmpty()) {
                res.message = 'There are no upcoming appointments on this patient\'s record.';
            } else {
                List<String> lines = new List<String>();
                for (SDO_Service_Appointment__c appt : appts) {
                    lines.add(describe(appt));
                }
                res.appointments = String.join(lines, '\n');
                res.message = 'Upcoming appointments found.';
            }
            results.add(res);
        }
        return results;
    }

    private static String describe(SDO_Service_Appointment__c appt) {
        String reference = String.isNotBlank(appt.External_ID__c) ? appt.External_ID__c : appt.Id;
        String line = reference + ': ' + AC_ClinicRules.formatForPatient(appt.Appointment_Time__c) +
            ', ' + (String.isNotBlank(appt.Department__c) ? appt.Department__c : 'Clinic') +
            (appt.Doctor_Account__r?.Name != null ? ' with ' + appt.Doctor_Account__r.Name : '') +
            ' (' + appt.Status__c + ')';
        if (AC_ClinicRules.isInsideNoticeWindow(appt.Appointment_Time__c)) {
            line += ' - less than ' + AC_ClinicRules.MIN_NOTICE_HOURS + ' hours away, so changes must go through the front desk';
        }
        return line;
    }
}
