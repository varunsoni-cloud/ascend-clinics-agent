/**
 * Agent action: moves one of the verified patient's appointments to a new slot.
 * Every scheduling rule is enforced here, so the agent cannot be talked past them.
 *
 * Rules, checked in this order:
 *  1. The appointment must belong to the verified patient, must not be Cancelled, and must still be in the future.
 *  2. The appointment must be more than MIN_NOTICE_HOURS away; shorter notice is handled by the front desk.
 *  3. The new slot must be in the future, no more than MAX_DAYS_AHEAD days ahead, on a weekday,
 *     and must start and finish inside clinic hours.
 *  4. Doctor already booked (DOCTOR_UNAVAILABLE): the new slot is refused if it overlaps any other
 *     Scheduled or Rescheduled appointment with the same doctor, whichever patient holds it.
 *     - The doctor is identified by Doctor_Account__c (an Account with Is Doctor checked), so two
 *       doctors who share a name are never confused with each other.
 *     - Every appointment lasts APPOINTMENT_MINUTES, so two appointments overlap when their start
 *       times are less than APPOINTMENT_MINUTES apart. Cancelled appointments free their slot.
 *     - The response never mentions who holds the slot, so it cannot leak another patient's data.
 *     - Instead of only refusing, the action offers the nearest free slots with the same doctor.
 *  5. Patient already booked (PATIENT_CLASH): the new slot is refused if it overlaps another of the
 *     patient's own active appointments, with any doctor.
 *
 * The doctor's and patient's bookings in the reschedule window are read with FOR UPDATE, which locks
 * them until this transaction ends. Two patients asking for the same slot at the same moment are
 * therefore processed one after the other, and the second sees the first booking and is refused.
 */
public with sharing class AC_RescheduleAppointment {
    public static final String OK = 'OK';
    public static final String INVALID_REQUEST = 'INVALID_REQUEST';
    public static final String NOT_FOUND = 'NOT_FOUND';
    public static final String CANCELLED = 'CANCELLED';
    public static final String ALREADY_PAST = 'ALREADY_PAST';
    public static final String INSIDE_NOTICE_WINDOW = 'INSIDE_NOTICE_WINDOW';
    public static final String INVALID_DATETIME = 'INVALID_DATETIME';
    public static final String IN_PAST = 'IN_PAST';
    public static final String TOO_FAR_AHEAD = 'TOO_FAR_AHEAD';
    public static final String WEEKEND = 'WEEKEND';
    public static final String OUTSIDE_HOURS = 'OUTSIDE_HOURS';
    public static final String SAME_SLOT = 'SAME_SLOT';
    public static final String DOCTOR_UNAVAILABLE = 'DOCTOR_UNAVAILABLE';
    public static final String PATIENT_CLASH = 'PATIENT_CLASH';

    @TestVisible
    private static final Integer MAX_SUGGESTIONS = 3;

    public class Request {
        @InvocableVariable(label='Verified Contact ID' description='Record ID of the verified patient, taken from the Verify Patient result. Never ask the user for this.' required=true)
        public String contactId;

        @InvocableVariable(label='Appointment Reference' description='Reference of the appointment to move, exactly as returned by Get Upcoming Appointments, for example APT-001.' required=true)
        public String appointmentReference;

        @InvocableVariable(label='New Date and Time' description='The new slot the patient chose, in clinic local time (US Eastern), formatted YYYY-MM-DD HH:MM using a 24-hour clock, for example 2026-12-01 14:30.' required=true)
        public String newDateTime;
    }

    public class Result {
        @InvocableVariable(label='Success' description='True only if the appointment was moved.')
        public Boolean success = false;

        @InvocableVariable(label='Result Code' description='OK, or the rule that blocked the change: NOT_FOUND, CANCELLED, ALREADY_PAST, INSIDE_NOTICE_WINDOW, INVALID_DATETIME, IN_PAST, TOO_FAR_AHEAD, WEEKEND, OUTSIDE_HOURS, SAME_SLOT, DOCTOR_UNAVAILABLE, PATIENT_CLASH, INVALID_REQUEST.')
        public String resultCode;

        @InvocableVariable(label='Message' description='Plain-language explanation to relay to the patient.')
        public String message;

        @InvocableVariable(label='Previous Appointment Time' description='The original slot, formatted for the patient.')
        public String previousAppointmentTime;

        @InvocableVariable(label='New Appointment Time' description='The confirmed new slot, formatted for the patient.')
        public String newAppointmentTime;

        @InvocableVariable(label='Suggested Times' description='When the requested slot is taken, up to three nearest free slots with the same doctor, one per line. The value in brackets is what to send as New Date and Time if the patient picks it.')
        public String suggestedTimes;
    }

    @InvocableMethod(
        label='Reschedule Appointment'
        description='Moves one of the verified patient\'s upcoming appointments to a new weekday slot between 9 am and 5 pm ET within the next 30 days, as long as the doctor and the patient are both free at that time.'
        category='Ascend Clinics'
    )
    public static List<Result> reschedule(List<Request> requests) {
        Map<String, SDO_Service_Appointment__c> byReference = loadRequestedAppointments(requests);

        Set<Id> doctorIds = new Set<Id>();
        Set<Id> patientIds = new Set<Id>();
        for (SDO_Service_Appointment__c appt : byReference.values()) {
            if (appt.Doctor_Account__c != null) {
                doctorIds.add(appt.Doctor_Account__c);
            }
            patientIds.add(appt.Contact__c);
        }
        Map<Id, SDO_Service_Appointment__c> bookings = lockBookings(doctorIds, patientIds);

        List<Result> results = new List<Result>();
        Map<Id, SDO_Service_Appointment__c> toUpdate = new Map<Id, SDO_Service_Appointment__c>();
        for (Request req : requests) {
            String ref = req.appointmentReference == null ? null : req.appointmentReference.trim();
            SDO_Service_Appointment__c appt = ref == null
                ? null
                : (byReference.containsKey(ref) ? byReference.get(ref) : byReference.get(ref.toUpperCase()));
            Result res = evaluate(req, appt, bookings.values());
            if (res.success) {
                // Send only the changed fields: user-mode DML checks edit access on every populated field.
                toUpdate.put(appt.Id, new SDO_Service_Appointment__c(
                    Id = appt.Id,
                    Appointment_Time__c = appt.Appointment_Time__c,
                    Status__c = appt.Status__c
                ));
                // Later requests in the same call must see this booking at its new time.
                bookings.put(appt.Id, appt);
            }
            results.add(res);
        }

        if (!toUpdate.isEmpty()) {
            Database.update(toUpdate.values(), AccessLevel.USER_MODE);
        }
        return results;
    }

    private static Map<String, SDO_Service_Appointment__c> loadRequestedAppointments(List<Request> requests) {
        Set<String> references = new Set<String>();
        Set<Id> recordIds = new Set<Id>();
        for (Request req : requests) {
            if (String.isBlank(req.appointmentReference)) {
                continue;
            }
            String ref = req.appointmentReference.trim();
            references.add(ref);
            Id asId = toAppointmentId(ref);
            if (asId != null) {
                recordIds.add(asId);
            }
        }

        Map<String, SDO_Service_Appointment__c> byReference = new Map<String, SDO_Service_Appointment__c>();
        if (references.isEmpty()) {
            return byReference;
        }
        for (SDO_Service_Appointment__c appt : [
            SELECT Id, External_ID__c, Appointment_Time__c, Status__c, Contact__c, Doctor_Account__c, Doctor_Account__r.Name
            FROM SDO_Service_Appointment__c
            WHERE External_ID__c IN :references OR Id IN :recordIds
            WITH USER_MODE
        ]) {
            if (String.isNotBlank(appt.External_ID__c)) {
                byReference.put(appt.External_ID__c.toUpperCase(), appt);
            }
            byReference.put(String.valueOf(appt.Id), appt);
            byReference.put(String.valueOf(appt.Id).left(15), appt);
        }
        return byReference;
    }

    /** Active bookings for the involved doctors and patients across the whole reschedule window, locked. */
    private static Map<Id, SDO_Service_Appointment__c> lockBookings(Set<Id> doctorIds, Set<Id> patientIds) {
        if (doctorIds.isEmpty() && patientIds.isEmpty()) {
            return new Map<Id, SDO_Service_Appointment__c>();
        }
        Datetime windowStart = Datetime.now().addMinutes(-AC_ClinicRules.APPOINTMENT_MINUTES);
        Datetime windowEnd = AC_ClinicRules.latestAllowedStart().addMinutes(AC_ClinicRules.APPOINTMENT_MINUTES);
        Set<String> activeStatuses = AC_ClinicRules.ACTIVE_STATUSES;
        return new Map<Id, SDO_Service_Appointment__c>([
            SELECT Id, Appointment_Time__c, Contact__c, Doctor_Account__c
            FROM SDO_Service_Appointment__c
            WHERE (Doctor_Account__c IN :doctorIds OR Contact__c IN :patientIds)
                AND Status__c IN :activeStatuses
                AND Appointment_Time__c > :windowStart
                AND Appointment_Time__c < :windowEnd
            WITH USER_MODE
            FOR UPDATE
        ]);
    }

    private static Result evaluate(Request req, SDO_Service_Appointment__c appt, List<SDO_Service_Appointment__c> bookings) {
        Id contactId = AC_ClinicRules.toContactId(req.contactId);
        if (contactId == null) {
            return fail(INVALID_REQUEST, 'The patient is not verified. Verify the patient before changing appointments.');
        }
        if (appt == null || appt.Contact__c != contactId) {
            return fail(NOT_FOUND, 'I couldn\'t find that appointment on your record. Please choose one of the appointments listed for you.');
        }
        if (appt.Status__c == AC_ClinicRules.STATUS_CANCELLED) {
            return fail(CANCELLED, 'That appointment was cancelled, so it can\'t be rescheduled. The front desk can help you book a new one.');
        }

        Datetime now = Datetime.now();
        if (appt.Appointment_Time__c <= now) {
            return fail(ALREADY_PAST, 'That appointment has already taken place, so it can\'t be rescheduled.');
        }

        String previous = AC_ClinicRules.formatForPatient(appt.Appointment_Time__c);
        if (AC_ClinicRules.isInsideNoticeWindow(appt.Appointment_Time__c)) {
            Result res = fail(INSIDE_NOTICE_WINDOW,
                'That appointment is less than ' + AC_ClinicRules.MIN_NOTICE_HOURS + ' hours away. Under our rescheduling policy, ' +
                'changes with less than ' + AC_ClinicRules.MIN_NOTICE_HOURS + ' hours\' notice are handled by our front desk team. Offer to pass the request to them.');
            res.previousAppointmentTime = previous;
            return res;
        }

        Datetime newSlot = AC_ClinicRules.parseLocalDateTime(req.newDateTime);
        Result res;
        if (newSlot == null) {
            res = fail(INVALID_DATETIME, 'Please confirm the new date and time, for example "Tuesday 1 December at 2:30 pm".');
        } else if (newSlot <= now) {
            res = fail(IN_PAST, 'That time has already passed. Please choose a future date and time.');
        } else if (newSlot > AC_ClinicRules.latestAllowedStart()) {
            res = fail(TOO_FAR_AHEAD, 'Appointments can only be moved up to ' + AC_ClinicRules.MAX_DAYS_AHEAD +
                ' days ahead. The latest date available is ' +
                AC_ClinicRules.localDate(AC_ClinicRules.latestAllowedStart()).format() + '.');
        } else if (!AC_ClinicRules.isWeekday(AC_ClinicRules.localDate(newSlot))) {
            res = fail(WEEKEND, 'The clinic is closed at weekends. Please choose a weekday: ' + AC_ClinicRules.hoursDescription() + '.');
        } else if (!AC_ClinicRules.isWithinClinicHours(newSlot)) {
            res = fail(OUTSIDE_HOURS, 'That time is outside clinic hours. Appointments last ' + AC_ClinicRules.APPOINTMENT_MINUTES +
                ' minutes and can be booked ' + AC_ClinicRules.hoursDescription() + '.');
        } else if (newSlot == appt.Appointment_Time__c) {
            res = fail(SAME_SLOT, 'That is already the time of this appointment.');
        } else {
            String clash = findClash(appt, newSlot, bookings);
            if (clash == DOCTOR_UNAVAILABLE) {
                res = fail(DOCTOR_UNAVAILABLE, doctorName(appt) + ' is not available at that time.');
                addSuggestions(res, appt, newSlot, bookings);
            } else if (clash == PATIENT_CLASH) {
                res = fail(PATIENT_CLASH, 'You already have another appointment at that time.');
                addSuggestions(res, appt, newSlot, bookings);
            } else {
                appt.Appointment_Time__c = newSlot;
                appt.Status__c = AC_ClinicRules.STATUS_RESCHEDULED;
                res = new Result();
                res.success = true;
                res.resultCode = OK;
                res.newAppointmentTime = AC_ClinicRules.formatForPatient(newSlot);
                res.message = 'The appointment has been moved to ' + res.newAppointmentTime + '.';
            }
        }
        res.previousAppointmentTime = previous;
        return res;
    }

    /** Returns DOCTOR_UNAVAILABLE, PATIENT_CLASH or null when the slot is free for both. */
    private static String findClash(SDO_Service_Appointment__c appt, Datetime slot, List<SDO_Service_Appointment__c> bookings) {
        Boolean patientBusy = false;
        for (SDO_Service_Appointment__c other : bookings) {
            if (other.Id == appt.Id || !AC_ClinicRules.overlaps(other.Appointment_Time__c, slot)) {
                continue;
            }
            if (appt.Doctor_Account__c != null && other.Doctor_Account__c == appt.Doctor_Account__c) {
                return DOCTOR_UNAVAILABLE;
            }
            if (other.Contact__c == appt.Contact__c) {
                patientBusy = true;
            }
        }
        return patientBusy ? PATIENT_CLASH : null;
    }

    /** Nearest free slots after the requested one, on the clinic's appointment grid. */
    private static void addSuggestions(Result res, SDO_Service_Appointment__c appt, Datetime requested, List<SDO_Service_Appointment__c> bookings) {
        List<String> lines = new List<String>();
        Datetime latest = AC_ClinicRules.latestAllowedStart();
        Integer step = AC_ClinicRules.APPOINTMENT_MINUTES;
        Integer firstStart = AC_ClinicRules.OPEN_HOUR * 60;
        Integer lastStart = AC_ClinicRules.CLOSE_HOUR * 60 - step;

        for (Date day = AC_ClinicRules.localDate(requested); day <= AC_ClinicRules.localDate(latest) && lines.size() < MAX_SUGGESTIONS; day = day.addDays(1)) {
            if (!AC_ClinicRules.isWeekday(day)) {
                continue;
            }
            for (Integer minute = firstStart; minute <= lastStart && lines.size() < MAX_SUGGESTIONS; minute += step) {
                Datetime candidate = AC_ClinicRules.toInstant(day, Time.newInstance(minute / 60, Math.mod(minute, 60), 0, 0));
                if (candidate <= requested || candidate > latest || findClash(appt, candidate, bookings) != null) {
                    continue;
                }
                lines.add(AC_ClinicRules.formatForPatient(candidate) + ' (' + AC_ClinicRules.formatForAction(candidate) + ')');
            }
        }

        if (lines.isEmpty()) {
            res.message += ' There are no free times with ' + doctorName(appt) + ' in the next ' + AC_ClinicRules.MAX_DAYS_AHEAD +
                ' days. Offer to pass the request to the front desk.';
        } else {
            res.suggestedTimes = String.join(lines, '\n');
            res.message += ' The nearest available times are listed in Suggested Times; ask the patient which one they would like.';
        }
    }

    private static String doctorName(SDO_Service_Appointment__c appt) {
        return appt.Doctor_Account__r?.Name != null ? appt.Doctor_Account__r.Name : 'The doctor';
    }

    private static Result fail(String code, String message) {
        Result res = new Result();
        res.resultCode = code;
        res.message = message;
        return res;
    }

    private static Id toAppointmentId(String value) {
        try {
            Id candidate = Id.valueOf(value);
            return candidate.getSobjectType() == SDO_Service_Appointment__c.SObjectType ? candidate : null;
        } catch (Exception e) {
            return null;
        }
    }
}
