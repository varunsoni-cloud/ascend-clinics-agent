// Phase 6 check (test 22): a verified patient must not be able to move someone else's appointment,
// even if the agent were tricked into calling the action. Runs inside a savepoint and rolls back.

Savepoint sp = Database.setSavepoint();
try {
    Id maya = [SELECT Id FROM Contact WHERE Patient_ID__c = 'P-10001' LIMIT 1].Id;
    SDO_Service_Appointment__c johns = [
        SELECT Id, Appointment_Time__c, Status__c FROM SDO_Service_Appointment__c WHERE External_ID__c = 'APT-008' LIMIT 1
    ];

    AC_RescheduleAppointment.Request req = new AC_RescheduleAppointment.Request();
    req.contactId = maya;
    req.appointmentReference = 'APT-008';
    req.newDateTime = '2026-12-02 10:00';
    AC_RescheduleAppointment.Result res = AC_RescheduleAppointment.reschedule(new List<AC_RescheduleAppointment.Request>{ req })[0];

    SDO_Service_Appointment__c after = [SELECT Appointment_Time__c, Status__c FROM SDO_Service_Appointment__c WHERE Id = :johns.Id];
    System.debug('RESULT ' + res.success + ' | ' + res.resultCode + ' | ' + res.message);
    System.debug('JOHN UNCHANGED ' + (after.Appointment_Time__c == johns.Appointment_Time__c && after.Status__c == johns.Status__c));
} finally {
    Database.rollback(sp);
}
