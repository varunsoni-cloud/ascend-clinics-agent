// Rehearsal data for the evening of Wednesday 25 November 2026 (IST). Same as demo_reset_2026-11-26.apex,
// except APT-003 sits on Wednesday 25 Nov at 4:30 PM US Eastern so Liam's 24-hour scenario works tonight
// (until 3:00 AM IST on Thursday). Run demo_reset_2026-11-26.apex before the real demo.

Map<String, List<Object>> plan = new Map<String, List<Object>>{
    // reference => { year, month, day, local hour, local minute, status }
    'APT-001' => new List<Object>{ 2026, 11, 30, 10, 0, 'Scheduled' },
    'APT-002' => new List<Object>{ 2026, 12, 7, 14, 0, 'Scheduled' },
    'APT-003' => new List<Object>{ 2026, 11, 25, 16, 30, 'Scheduled' },
    'APT-004' => new List<Object>{ 2026, 12, 2, 11, 0, 'Scheduled' },
    'APT-005' => new List<Object>{ 2026, 12, 3, 9, 30, 'Cancelled' },
    'APT-006' => new List<Object>{ 2026, 11, 12, 10, 0, 'Scheduled' },
    'APT-007' => new List<Object>{ 2026, 10, 22, 15, 0, 'Scheduled' },
    'APT-008' => new List<Object>{ 2026, 11, 27, 15, 0, 'Scheduled' },
    'APT-009' => new List<Object>{ 2026, 12, 1, 14, 0, 'Scheduled' }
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

System.debug('REHEARSAL cases deleted: ' + agentCases.size());
for (SDO_Service_Appointment__c a : [
    SELECT External_ID__c, Appointment_Time__c, Status__c, Contact__r.Name, Doctor_Account__r.Name
    FROM SDO_Service_Appointment__c
    WHERE External_ID__c IN :plan.keySet()
    ORDER BY External_ID__c
]) {
    System.debug('REHEARSAL ' + a.External_ID__c + ' | ' + a.Contact__r.Name + ' | ' + a.Doctor_Account__r.Name + ' | ' +
        AC_ClinicRules.formatForPatient(a.Appointment_Time__c) + ' [' + a.Status__c + ']');
}
