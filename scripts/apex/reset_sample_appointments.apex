// Re-dates the Ascend Clinics sample appointments relative to today, at clinic-local (US Eastern) times,
// and restores their original statuses. Re-run before each checkpoint and before the demo.
// Offsets are clinic working days (Mon-Fri) from today; negative values are in the past.
// APT-003 is always placed inside the 24-hour notice window so the "front desk" escalation can be shown.

Map<String, List<Object>> plan = new Map<String, List<Object>>{
    // reference => { working-day offset, local hour, local minute, status }
    'APT-001' => new List<Object>{ 3, 10, 0, 'Scheduled' },   // Maya - Cardiology - Dr. Rao (reschedule demo)
    'APT-002' => new List<Object>{ 8, 14, 0, 'Scheduled' },   // Maya - General Practice - Dr. Nguyen
    'APT-004' => new List<Object>{ 4, 11, 0, 'Scheduled' },   // Sofia - Pediatrics - Dr. Silva
    'APT-005' => new List<Object>{ 5, 9, 30, 'Cancelled' },   // Sofia - Pediatrics - Dr. Silva (cancelled, must not be listed)
    'APT-006' => new List<Object>{ -10, 10, 0, 'Scheduled' }, // Noah - General Practice - Dr. Nguyen (past)
    'APT-007' => new List<Object>{ -25, 15, 0, 'Scheduled' }, // Noah - Orthopedics - Dr. Haddad (past)
    'APT-008' => new List<Object>{ 2, 15, 0, 'Scheduled' },   // John - Orthopedics - Dr. Haddad
    'APT-009' => new List<Object>{ 5, 11, 0, 'Scheduled' }    // John - Cardiology - Dr. Rao (blocks Maya's clash test)
};

Date today = AC_ClinicRules.localDate(System.now());

Date addWorkingDays(Date start, Integer offset) {
    Date d = start;
    Integer step = offset < 0 ? -1 : 1;
    Integer remaining = Math.abs(offset);
    while (remaining > 0) {
        d = d.addDays(step);
        if (AC_ClinicRules.isWeekday(d)) {
            remaining--;
        }
    }
    return d;
}

List<SDO_Service_Appointment__c> appts = [
    SELECT Id, External_ID__c, Appointment_Time__c, Status__c
    FROM SDO_Service_Appointment__c
    WHERE External_ID__c LIKE 'APT-%'
];

for (SDO_Service_Appointment__c a : appts) {
    if (a.External_ID__c == 'APT-003') {
        // Latest clinic-hours slot that is still less than 24 hours away; falls back to now + 20h at weekends.
        Long halfHour = 30L * 60L * 1000L;
        Long nowMs = System.now().getTime();
        Datetime chosen = Datetime.newInstance(((nowMs + 20L * 60L * 60L * 1000L) / halfHour) * halfHour);
        for (Long t = ((nowMs / halfHour) + 2) * halfHour; t < nowMs + 24L * 60L * 60L * 1000L; t += halfHour) {
            Datetime slot = Datetime.newInstance(t);
            if (AC_ClinicRules.isWeekday(AC_ClinicRules.localDate(slot)) && AC_ClinicRules.isWithinClinicHours(slot)) {
                chosen = slot;
            }
        }
        a.Appointment_Time__c = chosen;
        a.Status__c = 'Scheduled';
        continue;
    }
    List<Object> p = plan.get(a.External_ID__c);
    if (p == null) {
        continue;
    }
    Date day = addWorkingDays(today, (Integer) p[0]);
    a.Appointment_Time__c = AC_ClinicRules.toInstant(day, Time.newInstance((Integer) p[1], (Integer) p[2], 0, 0));
    a.Status__c = (String) p[3];
}
update appts;

for (SDO_Service_Appointment__c a : appts) {
    System.debug(a.External_ID__c + ' -> ' + AC_ClinicRules.formatForPatient(a.Appointment_Time__c) + ' [' + a.Status__c + ']');
}
