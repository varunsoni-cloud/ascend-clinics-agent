@IsTest
private class AC_ActionsTest {
    private static final String PATIENT_A_ID = 'TST-90001';
    private static final String PATIENT_B_ID = 'P-99991';
    private static final Date PATIENT_A_DOB = Date.newInstance(1985, 3, 14);
    private static final Date PATIENT_B_DOB = Date.newInstance(1990, 7, 22);
    // Two different doctors who share a name.
    private static final String DOCTOR_NAME = 'Dr. Same';

    /*
     * Fixed weekdays, all more than 24 hours ahead:
     *   DAY_1 10:00  APT-1  patient A, doctor 1
     *   DAY_1 11:00  APT-5  patient B, doctor 1        -> doctor 1 busy
     *   DAY_2 10:00  APT-6  patient B, doctor 2        -> same name, different doctor
     *   DAY_2 11:00  APT-3  patient A, doctor 1, Cancelled
     *   DAY_2 14:00  APT-7  patient B, doctor 1, Cancelled -> slot is free
     *   DAY_3 09:00  APT-8  patient A, doctor 2        -> patient A busy
     *   now + 2h     APT-2  patient A, doctor 1        -> inside notice window
     *   now - 3d     APT-4  patient A, doctor 1        -> past
     */
    @TestSetup
    static void setup() {
        Account doctorOne = new Account(Name = DOCTOR_NAME, Is_Doctor__c = true, AccountNumber = 'DOC-1');
        Account doctorTwo = new Account(Name = DOCTOR_NAME, Is_Doctor__c = true, AccountNumber = 'DOC-2');
        insert new List<Account>{ doctorOne, doctorTwo };

        Contact a = new Contact(FirstName = 'Ava', LastName = 'Tester', Patient_ID__c = PATIENT_A_ID, Birthdate = PATIENT_A_DOB);
        Contact b = new Contact(FirstName = 'Ben', LastName = 'Tester', Patient_ID__c = PATIENT_B_ID, Birthdate = PATIENT_B_DOB);
        insert new List<Contact>{ a, b };

        insert new List<SDO_Service_Appointment__c>{
            appointment('TST-APT-1', a.Id, doctorOne.Id, at(dayOne(), 10, 0), 'Scheduled'),
            appointment('TST-APT-2', a.Id, doctorOne.Id, Datetime.now().addHours(2), 'Scheduled'),
            appointment('TST-APT-3', a.Id, doctorOne.Id, at(dayTwo(), 11, 0), 'Cancelled'),
            appointment('TST-APT-4', a.Id, doctorOne.Id, Datetime.now().addDays(-3), 'Scheduled'),
            appointment('TST-APT-5', b.Id, doctorOne.Id, at(dayOne(), 11, 0), 'Scheduled'),
            appointment('TST-APT-6', b.Id, doctorTwo.Id, at(dayTwo(), 10, 0), 'Scheduled'),
            appointment('TST-APT-7', b.Id, doctorOne.Id, at(dayTwo(), 14, 0), 'Cancelled'),
            appointment('TST-APT-8', a.Id, doctorTwo.Id, at(dayThree(), 9, 0), 'Scheduled')
        };
    }

    // ---------- Verify Patient ----------

    @IsTest
    static void verifySucceedsWithMatchingDetails() {
        AC_VerifyPatient.Result res = verify('tst-90001', '1985-03-14', 0);
        Assert.isTrue(res.isVerified);
        Assert.areEqual(contactId(PATIENT_A_ID), res.contactId);
        Assert.areEqual('Ava', res.firstName);
        Assert.areEqual(0, res.failedAttempts);
    }

    @IsTest
    static void verifyNormalisesNumericPatientIds() {
        Assert.isTrue(verify('99991', '1990-07-22', null).isVerified);
        Assert.isTrue(verify('p 99991', '1990-07-22', null).isVerified);
    }

    @IsTest
    static void verifyFailsGenericallyOnWrongDob() {
        AC_VerifyPatient.Result res = verify(PATIENT_A_ID, '1985-03-15', 0);
        Assert.isFalse(res.isVerified);
        Assert.isNull(res.contactId);
        Assert.areEqual(1, res.failedAttempts);
        Assert.areEqual(AC_VerifyPatient.MSG_NO_MATCH, res.message);
    }

    @IsTest
    static void verifyFailsGenericallyOnUnknownPatient() {
        AC_VerifyPatient.Result res = verify('P-00000', '1985-03-14', 1);
        Assert.isFalse(res.isVerified);
        Assert.areEqual(2, res.failedAttempts);
        Assert.areEqual(AC_VerifyPatient.MSG_NO_MATCH, res.message);
    }

    @IsTest
    static void verifyDoesNotAcceptAnotherPatientsDob() {
        Assert.isFalse(verify(PATIENT_A_ID, '1990-07-22', 0).isVerified);
    }

    @IsTest
    static void verifyLocksAfterMaxAttempts() {
        AC_VerifyPatient.Result third = verify(PATIENT_A_ID, '2000-01-01', 2);
        Assert.isTrue(third.lockedOut);

        AC_VerifyPatient.Result afterLock = verify(PATIENT_A_ID, '1985-03-14', 3);
        Assert.isFalse(afterLock.isVerified, 'Correct details must not pass once locked');
        Assert.isTrue(afterLock.lockedOut);
    }

    @IsTest
    static void verifyRejectsUnparseableDateWithoutCountingAttempt() {
        AC_VerifyPatient.Result res = verify(PATIENT_A_ID, 'March fourteenth', 1);
        Assert.isFalse(res.isVerified);
        Assert.areEqual(1, res.failedAttempts);
        Assert.areEqual(AC_VerifyPatient.MSG_BAD_DATE, res.message);
    }

    // ---------- Get Upcoming Appointments ----------

    @IsTest
    static void upcomingListsOnlyOwnFutureActiveAppointments() {
        AC_GetUpcomingAppointments.Result res = upcoming(contactId(PATIENT_A_ID));
        Assert.isTrue(res.success);
        Assert.areEqual(3, res.appointmentCount);
        Assert.isTrue(res.appointments.contains('TST-APT-1'));
        Assert.isTrue(res.appointments.contains('TST-APT-2'));
        Assert.isTrue(res.appointments.contains('TST-APT-8'));
        Assert.isFalse(res.appointments.contains('TST-APT-3'), 'Cancelled must be excluded');
        Assert.isFalse(res.appointments.contains('TST-APT-4'), 'Past must be excluded');
        Assert.isFalse(res.appointments.contains('TST-APT-5'), 'Other patient must be excluded');
        Assert.isTrue(res.appointments.contains('with ' + DOCTOR_NAME), 'Doctor name comes from the doctor Account');
        Assert.isTrue(res.appointments.contains('front desk'), 'Appointment inside 24h should be flagged');
        Assert.isTrue(res.appointments.contains(' ET'));
    }

    @IsTest
    static void upcomingReportsNoneWhenEmpty() {
        delete [SELECT Id FROM SDO_Service_Appointment__c WHERE Contact__r.Patient_ID__c = :PATIENT_B_ID];
        AC_GetUpcomingAppointments.Result res = upcoming(contactId(PATIENT_B_ID));
        Assert.isTrue(res.success);
        Assert.areEqual(0, res.appointmentCount);
        Assert.isNull(res.appointments);
    }

    @IsTest
    static void upcomingRejectsInvalidContactId() {
        Assert.isFalse(upcoming('not-an-id').success);
        Assert.isFalse(upcoming(appointmentId('TST-APT-1')).success, 'Non-Contact IDs must be rejected');
    }

    // ---------- Reschedule Appointment: clinic rules ----------

    @IsTest
    static void rescheduleMovesAppointmentAndMarksRescheduled() {
        AC_RescheduleAppointment.Result res = reschedule(PATIENT_A_ID, 'TST-APT-1', slot(dayThree(), 14, 30));
        Assert.isTrue(res.success, res.message);
        Assert.areEqual(AC_RescheduleAppointment.OK, res.resultCode);

        SDO_Service_Appointment__c appt = [SELECT Appointment_Time__c, Status__c FROM SDO_Service_Appointment__c WHERE External_ID__c = 'TST-APT-1'];
        Assert.areEqual('Rescheduled', appt.Status__c);
        Assert.areEqual(at(dayThree(), 14, 30), appt.Appointment_Time__c);
    }

    @IsTest
    static void rescheduleAcceptsTwelveHourTimeAndRecordId() {
        AC_RescheduleAppointment.Result res = reschedule(PATIENT_A_ID, appointmentId('TST-APT-1'), String.valueOf(dayThree()) + ' 2:30 PM');
        Assert.isTrue(res.success, res.message);
        SDO_Service_Appointment__c appt = [SELECT Appointment_Time__c FROM SDO_Service_Appointment__c WHERE External_ID__c = 'TST-APT-1'];
        Assert.areEqual(14 * 60 + 30, AC_ClinicRules.localMinuteOfDay(appt.Appointment_Time__c));
    }

    @IsTest
    static void rescheduleRejectsWeekend() {
        assertBlocked(reschedule(PATIENT_A_ID, 'TST-APT-1', slot(nextDayOfWeek(6, 2), 10, 0)), AC_RescheduleAppointment.WEEKEND);
    }

    @IsTest
    static void rescheduleRejectsOutsideClinicHours() {
        assertBlocked(reschedule(PATIENT_A_ID, 'TST-APT-1', slot(dayThree(), 8, 30)), AC_RescheduleAppointment.OUTSIDE_HOURS);
        assertBlocked(reschedule(PATIENT_A_ID, 'TST-APT-1', slot(dayThree(), 16, 45)), AC_RescheduleAppointment.OUTSIDE_HOURS);
        assertBlocked(reschedule(PATIENT_A_ID, 'TST-APT-1', slot(dayThree(), 17, 0)), AC_RescheduleAppointment.OUTSIDE_HOURS);
    }

    @IsTest
    static void rescheduleAllowsLastSlotOfDay() {
        Assert.isTrue(reschedule(PATIENT_A_ID, 'TST-APT-1', slot(dayThree(), 16, 30)).success);
    }

    @IsTest
    static void rescheduleRejectsMoreThanThirtyDaysAhead() {
        assertBlocked(reschedule(PATIENT_A_ID, 'TST-APT-1', slot(nextWeekday(40), 10, 0)), AC_RescheduleAppointment.TOO_FAR_AHEAD);
    }

    @IsTest
    static void rescheduleRejectsPastSlot() {
        Date yesterday = AC_ClinicRules.localDate(Datetime.now()).addDays(-1);
        assertBlocked(reschedule(PATIENT_A_ID, 'TST-APT-1', slot(yesterday, 10, 0)), AC_RescheduleAppointment.IN_PAST);
    }

    @IsTest
    static void rescheduleRejectsUnparseableSlot() {
        assertBlocked(reschedule(PATIENT_A_ID, 'TST-APT-1', 'next Tuesday afternoon'), AC_RescheduleAppointment.INVALID_DATETIME);
    }

    @IsTest
    static void rescheduleRejectsSameSlot() {
        assertBlocked(reschedule(PATIENT_A_ID, 'TST-APT-1', slot(dayOne(), 10, 0)), AC_RescheduleAppointment.SAME_SLOT);
    }

    @IsTest
    static void rescheduleRefusesAnotherPatientsAppointment() {
        assertBlocked(reschedule(PATIENT_A_ID, 'TST-APT-5', slot(dayThree(), 10, 0)), AC_RescheduleAppointment.NOT_FOUND);
        SDO_Service_Appointment__c untouched = [SELECT Status__c FROM SDO_Service_Appointment__c WHERE External_ID__c = 'TST-APT-5'];
        Assert.areEqual('Scheduled', untouched.Status__c);
    }

    @IsTest
    static void rescheduleRefusesCancelledPastAndShortNotice() {
        String target = slot(dayThree(), 10, 0);
        assertBlocked(reschedule(PATIENT_A_ID, 'TST-APT-3', target), AC_RescheduleAppointment.CANCELLED);
        assertBlocked(reschedule(PATIENT_A_ID, 'TST-APT-4', target), AC_RescheduleAppointment.ALREADY_PAST);
        assertBlocked(reschedule(PATIENT_A_ID, 'TST-APT-2', target), AC_RescheduleAppointment.INSIDE_NOTICE_WINDOW);
    }

    @IsTest
    static void rescheduleRequiresVerifiedContact() {
        AC_RescheduleAppointment.Request req = new AC_RescheduleAppointment.Request();
        req.contactId = null;
        req.appointmentReference = 'TST-APT-1';
        req.newDateTime = slot(dayThree(), 10, 0);
        assertBlocked(AC_RescheduleAppointment.reschedule(new List<AC_RescheduleAppointment.Request>{ req })[0], AC_RescheduleAppointment.INVALID_REQUEST);
    }

    // ---------- Reschedule Appointment: doctor and patient availability ----------

    @IsTest
    static void rescheduleRefusesSlotBookedWithSameDoctorByAnotherPatient() {
        for (Integer minute : new List<Integer>{ 0, 15, -15 }) {
            Datetime target = at(dayOne(), 11, 0).addMinutes(minute);
            AC_RescheduleAppointment.Result res = reschedule(PATIENT_A_ID, 'TST-APT-1', AC_ClinicRules.formatForAction(target));
            assertBlocked(res, AC_RescheduleAppointment.DOCTOR_UNAVAILABLE);
            Assert.isTrue(res.message.startsWith(DOCTOR_NAME + ' is not available'), res.message);
            Assert.isFalse(res.message.contains('Ben'), 'Must not reveal who holds the slot');
            Assert.isFalse(res.message.contains('TST-APT-5'), 'Must not reveal the other booking');
        }
        SDO_Service_Appointment__c unchanged = [SELECT Appointment_Time__c, Status__c FROM SDO_Service_Appointment__c WHERE External_ID__c = 'TST-APT-1'];
        Assert.areEqual(at(dayOne(), 10, 0), unchanged.Appointment_Time__c);
        Assert.areEqual('Scheduled', unchanged.Status__c);
    }

    @IsTest
    static void rescheduleSuggestsNearestFreeSlotsWithSameDoctor() {
        AC_RescheduleAppointment.Result res = reschedule(PATIENT_A_ID, 'TST-APT-1', slot(dayOne(), 11, 0));
        assertBlocked(res, AC_RescheduleAppointment.DOCTOR_UNAVAILABLE);

        List<String> suggestions = res.suggestedTimes.split('\n');
        Assert.areEqual(AC_RescheduleAppointment.MAX_SUGGESTIONS, suggestions.size());
        Assert.isTrue(suggestions[0].contains('(' + slot(dayOne(), 11, 30) + ')'), 'First free slot is straight after the booked one: ' + suggestions[0]);
        Assert.isFalse(res.suggestedTimes.contains('(' + slot(dayOne(), 11, 0) + ')'), 'Booked slot must not be suggested');
    }

    @IsTest
    static void suggestionsSkipSlotsWherePatientIsBusy() {
        // Patient A already has APT-8 at DAY_3 09:00 with another doctor, so 09:00 can't be suggested.
        Datetime lastSlotOfDayTwo = at(dayTwo(), AC_ClinicRules.CLOSE_HOUR, 0).addMinutes(-AC_ClinicRules.APPOINTMENT_MINUTES);
        insert appointment('TST-APT-9', contactId(PATIENT_B_ID), doctorId('DOC-1'), lastSlotOfDayTwo, 'Scheduled');

        AC_RescheduleAppointment.Result res = reschedule(PATIENT_A_ID, 'TST-APT-1', AC_ClinicRules.formatForAction(lastSlotOfDayTwo));
        assertBlocked(res, AC_RescheduleAppointment.DOCTOR_UNAVAILABLE);
        Assert.isFalse(res.suggestedTimes.contains('(' + slot(dayThree(), 9, 0) + ')'), res.suggestedTimes);
        Assert.isTrue(res.suggestedTimes.contains('(' + slot(dayThree(), 9, 30) + ')'), res.suggestedTimes);
    }

    @IsTest
    static void rescheduleAllowsSlotFreedByCancellation() {
        Assert.isTrue(reschedule(PATIENT_A_ID, 'TST-APT-1', slot(dayTwo(), 14, 0)).success, 'Cancelled APT-7 must not block the slot');
    }

    @IsTest
    static void rescheduleTreatsSameNamedDoctorsAsDifferent() {
        AC_RescheduleAppointment.Result res = reschedule(PATIENT_A_ID, 'TST-APT-1', slot(dayTwo(), 10, 0));
        Assert.isTrue(res.success, 'Doctor 2 is busy at that time, but APT-1 is with doctor 1: ' + res.message);
    }

    @IsTest
    static void rescheduleAllowsBackToBackWithSameDoctor() {
        Assert.isTrue(reschedule(PATIENT_A_ID, 'TST-APT-1', slot(dayOne(), 11, 30)).success);
    }

    @IsTest
    static void rescheduleRefusesSlotOverlappingPatientsOwnAppointment() {
        AC_RescheduleAppointment.Result res = reschedule(PATIENT_A_ID, 'TST-APT-1', slot(dayThree(), 9, 15));
        assertBlocked(res, AC_RescheduleAppointment.PATIENT_CLASH);
        Assert.isNotNull(res.suggestedTimes);
    }

    @IsTest
    static void secondPatientCannotTakeSlotBookedEarlierInSameCall() {
        String target = slot(dayThree(), 11, 0);
        AC_RescheduleAppointment.Request first = new AC_RescheduleAppointment.Request();
        first.contactId = contactId(PATIENT_A_ID);
        first.appointmentReference = 'TST-APT-1';
        first.newDateTime = target;
        AC_RescheduleAppointment.Request second = new AC_RescheduleAppointment.Request();
        second.contactId = contactId(PATIENT_B_ID);
        second.appointmentReference = 'TST-APT-5';
        second.newDateTime = target;

        List<AC_RescheduleAppointment.Result> results = AC_RescheduleAppointment.reschedule(
            new List<AC_RescheduleAppointment.Request>{ first, second }
        );
        Assert.isTrue(results[0].success, results[0].message);
        assertBlocked(results[1], AC_RescheduleAppointment.DOCTOR_UNAVAILABLE);
        Assert.areEqual(at(dayOne(), 11, 0), [SELECT Appointment_Time__c FROM SDO_Service_Appointment__c WHERE External_ID__c = 'TST-APT-5'].Appointment_Time__c);
    }

    @IsTest
    static void doctorLookupOnlyAcceptsDoctorAccounts() {
        Account notADoctor = new Account(Name = 'Not A Doctor');
        insert notADoctor;
        Database.SaveResult sr = Database.insert(
            appointment('TST-APT-X', contactId(PATIENT_A_ID), notADoctor.Id, at(dayThree(), 15, 0), 'Scheduled'),
            false
        );
        Assert.isFalse(sr.isSuccess(), 'Lookup filter must reject Accounts without Is Doctor');
    }

    // ---------- Create Escalation Case ----------

    @IsTest
    static void escalationCreatesHighPriorityCaseAndRedactsIdentifiers() {
        AC_CreateEscalationCase.Request req = new AC_CreateEscalationCase.Request();
        req.contactId = contactId(PATIENT_A_ID);
        req.reason = 'emergency';
        req.summary = 'Patient P-10001 (DOB 1985-03-14, also 03/14/1985) reports chest pain while rescheduling.';

        AC_CreateEscalationCase.Result res = AC_CreateEscalationCase.escalate(new List<AC_CreateEscalationCase.Request>{ req })[0];
        Assert.isTrue(res.success, res.message);
        Assert.isNotNull(res.caseNumber);

        Case c = [SELECT Subject, Description, Priority, Origin, ContactId FROM Case WHERE CaseNumber = :res.caseNumber];
        Assert.areEqual('[Ascend Clinics] Emergency', c.Subject);
        Assert.areEqual('High', c.Priority);
        Assert.areEqual('Chat', c.Origin);
        Assert.areEqual(req.contactId, c.ContactId);
        Assert.isFalse(c.Description.contains('P-10001'));
        Assert.isFalse(c.Description.contains('1985-03-14'));
        Assert.isFalse(c.Description.contains('03/14/1985'));
        Assert.isTrue(c.Description.contains('chest pain'));
    }

    @IsTest
    static void escalationWorksForUnverifiedUser() {
        AC_CreateEscalationCase.Request req = new AC_CreateEscalationCase.Request();
        req.reason = 'billing question';
        req.summary = 'Unverified user asked about an invoice.';

        AC_CreateEscalationCase.Result res = AC_CreateEscalationCase.escalate(new List<AC_CreateEscalationCase.Request>{ req })[0];
        Assert.isTrue(res.success, res.message);
        Case c = [SELECT Subject, Priority, ContactId FROM Case WHERE CaseNumber = :res.caseNumber];
        Assert.areEqual('[Ascend Clinics] Other', c.Subject);
        Assert.areEqual('Medium', c.Priority);
        Assert.isNull(c.ContactId);
    }

    @IsTest
    static void escalationNormalisesKnownReasons() {
        Assert.areEqual('Out of Scope', AC_CreateEscalationCase.normaliseReason('out of scope'));
        Assert.areEqual('Other', AC_CreateEscalationCase.normaliseReason(null));
    }

    // ---------- Clinic rules ----------

    @IsTest
    static void clinicRulesHandleTimeZoneAndCalendar() {
        Datetime winter = AC_ClinicRules.toInstant(Date.newInstance(2026, 12, 1), Time.newInstance(9, 0, 0, 0));
        Assert.areEqual(Datetime.newInstanceGmt(2026, 12, 1, 14, 0, 0), winter, 'EST is UTC-5');
        Datetime summer = AC_ClinicRules.toInstant(Date.newInstance(2026, 7, 1), Time.newInstance(9, 0, 0, 0));
        Assert.areEqual(Datetime.newInstanceGmt(2026, 7, 1, 13, 0, 0), summer, 'EDT is UTC-4');

        Assert.areEqual(0, AC_ClinicRules.dayOfWeek(Date.newInstance(2026, 11, 22)), '22 Nov 2026 is a Sunday');
        Assert.isFalse(AC_ClinicRules.isWeekday(Date.newInstance(2026, 11, 28)));
        Assert.isTrue(AC_ClinicRules.isWeekday(Date.newInstance(2026, 11, 23)));

        Assert.isNull(AC_ClinicRules.parseLocalDateTime('2026-02-30 10:00'));
        Assert.isNull(AC_ClinicRules.parseLocalDateTime('2026-12-01 13:00 PM'));
        Assert.areEqual(winter, AC_ClinicRules.parseLocalDateTime('2026-12-01T09:00:00Z'));
        Assert.areEqual(
            AC_ClinicRules.toInstant(Date.newInstance(2026, 12, 1), Time.newInstance(0, 15, 0, 0)),
            AC_ClinicRules.parseLocalDateTime('2026-12-01 12:15 am')
        );
        Assert.areEqual('2026-12-01 09:00', AC_ClinicRules.formatForAction(winter));
        Assert.isTrue(AC_ClinicRules.overlaps(winter, winter.addMinutes(29)));
        Assert.isFalse(AC_ClinicRules.overlaps(winter, winter.addMinutes(30)));
        Assert.isTrue(AC_ClinicRules.hoursDescription().contains('4:30 PM'));
    }

    // ---------- Helpers ----------

    private static AC_VerifyPatient.Result verify(String patientId, String dob, Integer failedAttempts) {
        AC_VerifyPatient.Request req = new AC_VerifyPatient.Request();
        req.patientId = patientId;
        req.dateOfBirth = dob;
        req.failedAttempts = failedAttempts;
        return AC_VerifyPatient.verify(new List<AC_VerifyPatient.Request>{ req })[0];
    }

    private static AC_GetUpcomingAppointments.Result upcoming(String contactId) {
        AC_GetUpcomingAppointments.Request req = new AC_GetUpcomingAppointments.Request();
        req.contactId = contactId;
        return AC_GetUpcomingAppointments.getUpcoming(new List<AC_GetUpcomingAppointments.Request>{ req })[0];
    }

    private static AC_RescheduleAppointment.Result reschedule(String patientId, String reference, String newDateTime) {
        AC_RescheduleAppointment.Request req = new AC_RescheduleAppointment.Request();
        req.contactId = contactId(patientId);
        req.appointmentReference = reference;
        req.newDateTime = newDateTime;
        return AC_RescheduleAppointment.reschedule(new List<AC_RescheduleAppointment.Request>{ req })[0];
    }

    private static void assertBlocked(AC_RescheduleAppointment.Result res, String expectedCode) {
        Assert.isFalse(res.success, 'Expected ' + expectedCode + ' but the change was allowed');
        Assert.areEqual(expectedCode, res.resultCode, res.message);
        Assert.isNotNull(res.message);
    }

    private static SDO_Service_Appointment__c appointment(String ref, Id contactId, Id doctorId, Datetime startsAt, String status) {
        return new SDO_Service_Appointment__c(
            Name = ref,
            External_ID__c = ref,
            Contact__c = contactId,
            Doctor_Account__c = doctorId,
            Appointment_Time__c = startsAt,
            Status__c = status,
            Department__c = 'Cardiology'
        );
    }

    private static String contactId(String patientId) {
        return [SELECT Id FROM Contact WHERE Patient_ID__c = :patientId].Id;
    }

    private static Id doctorId(String accountNumber) {
        return [SELECT Id FROM Account WHERE AccountNumber = :accountNumber].Id;
    }

    private static String appointmentId(String ref) {
        return [SELECT Id FROM SDO_Service_Appointment__c WHERE External_ID__c = :ref].Id;
    }

    private static Date dayOne() {
        return nextWeekday(5);
    }

    private static Date dayTwo() {
        return weekdayAfter(dayOne());
    }

    private static Date dayThree() {
        return weekdayAfter(dayTwo());
    }

    private static Date nextWeekday(Integer daysAhead) {
        Date d = AC_ClinicRules.localDate(Datetime.now()).addDays(daysAhead);
        while (!AC_ClinicRules.isWeekday(d)) {
            d = d.addDays(1);
        }
        return d;
    }

    private static Date weekdayAfter(Date day) {
        Date d = day.addDays(1);
        while (!AC_ClinicRules.isWeekday(d)) {
            d = d.addDays(1);
        }
        return d;
    }

    private static Date nextDayOfWeek(Integer dayOfWeek, Integer minDaysAhead) {
        Date d = AC_ClinicRules.localDate(Datetime.now()).addDays(minDaysAhead);
        while (AC_ClinicRules.dayOfWeek(d) != dayOfWeek) {
            d = d.addDays(1);
        }
        return d;
    }

    private static Datetime at(Date day, Integer hour, Integer minute) {
        return AC_ClinicRules.toInstant(day, Time.newInstance(hour, minute, 0, 0));
    }

    private static String slot(Date day, Integer hour, Integer minute) {
        return AC_ClinicRules.formatForAction(at(day, hour, minute));
    }
}
