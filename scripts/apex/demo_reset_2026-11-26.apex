// Demo data for the business demo on Thursday 26 November 2026, 11:00 AM IST (00:30 AM US Eastern).
// Pins every sample appointment to a fixed clinic-local (US Eastern) slot, restores statuses, and deletes
// the Cases the agent user created during rehearsals. Safe to re-run any number of times before the demo.
// APT-003 must stay less than 24 hours after the demo, so it sits on Thursday 26 Nov (US Thanksgiving)
// because no other clinic slot falls inside that window.

Map<String, List<Object>> plan = new Map<String, List<Object>>{
    // reference => { year, month, day, local hour, local minute, status }
    'APT-001' => new List<Object>{ 2026, 11, 30, 10, 0, 'Scheduled' },  // Maya - Cardiology - Dr. Rao (reschedule story)
    'APT-002' => new List<Object>{ 2026, 12, 7, 14, 0, 'Scheduled' },   // Maya - General Practice - Dr. Nguyen
    'APT-003' => new List<Object>{ 2026, 11, 26, 14, 0, 'Scheduled' },  // Liam - Dermatology - Dr. Okafor (inside 24h window)
    'APT-004' => new List<Object>{ 2026, 12, 2, 11, 0, 'Scheduled' },   // Sofia - Pediatrics - Dr. Silva
    'APT-005' => new List<Object>{ 2026, 12, 3, 9, 30, 'Cancelled' },   // Sofia - Pediatrics - Dr. Silva (cancelled, hidden)
    'APT-006' => new List<Object>{ 2026, 11, 12, 10, 0, 'Scheduled' },  // Noah - General Practice - Dr. Nguyen (past)
    'APT-007' => new List<Object>{ 2026, 10, 22, 15, 0, 'Scheduled' },  // Noah - Orthopedics - Dr. Haddad (past)
    'APT-008' => new List<Object>{ 2026, 11, 27, 15, 0, 'Scheduled' },  // John - Orthopedics - Dr. Haddad
    'APT-009' => new List<Object>{ 2026, 12, 1, 14, 0, 'Scheduled' }    // John - Cardiology - Dr. Rao (blocks Maya's 2 PM request)
};

List<SDO_Service_Appointment__c> appts = [
    SELECT Id, Name, External_ID__c, Appointment_Time__c, Status__c
    FROM SDO_Service_Appointment__c
    WHERE External_ID__c IN :plan.keySet()
];
for (SDO_Service_Appointment__c a : appts) {
    List<Object> p = plan.get(a.External_ID__c);
    a.Name = a.External_ID__c;
    Date day = Date.newInstance((Integer) p[0], (Integer) p[1], (Integer) p[2]);
    a.Appointment_Time__c = AC_ClinicRules.toInstant(day, Time.newInstance((Integer) p[3], (Integer) p[4], 0, 0));
    a.Status__c = (String) p[5];
}
update appts;

User agentUser = [SELECT Id FROM User WHERE Id IN (SELECT BotUserId FROM BotDefinition WHERE DeveloperName = 'Ascend_Clinics_Assistant')];
List<Case> agentCases = [SELECT Id FROM Case WHERE CreatedById = :agentUser.Id];
delete agentCases;

System.debug('DEMO cases deleted: ' + agentCases.size());
for (SDO_Service_Appointment__c a : [
    SELECT External_ID__c, Appointment_Time__c, Status__c, Contact__r.Name, Doctor_Account__r.Name
    FROM SDO_Service_Appointment__c
    WHERE External_ID__c IN :plan.keySet()
    ORDER BY External_ID__c
]) {
    System.debug('DEMO ' + a.External_ID__c + ' | ' + a.Contact__r.Name + ' | ' + a.Doctor_Account__r.Name + ' | ' +
        AC_ClinicRules.formatForPatient(a.Appointment_Time__c) + ' [' + a.Status__c + ']');
}
