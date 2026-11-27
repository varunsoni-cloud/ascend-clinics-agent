// Phase 4: create doctor Accounts, link appointments to them, and add a double-booking test appointment.
// Safe to re-run: doctors are matched by name among Accounts with Is Doctor checked.

Set<String> doctorNames = new Set<String>();
List<SDO_Service_Appointment__c> appointments = [
    SELECT Id, External_ID__c, Doctor__c, Doctor_Account__c
    FROM SDO_Service_Appointment__c
    WHERE External_ID__c LIKE 'APT-%'
];
for (SDO_Service_Appointment__c appt : appointments) {
    if (String.isNotBlank(appt.Doctor__c)) {
        doctorNames.add(appt.Doctor__c.trim());
    }
}

Map<String, Account> doctorsByName = new Map<String, Account>();
for (Account doctor : [SELECT Id, Name FROM Account WHERE Is_Doctor__c = true AND Name IN :doctorNames]) {
    doctorsByName.put(doctor.Name, doctor);
}
List<Account> newDoctors = new List<Account>();
for (String name : doctorNames) {
    if (!doctorsByName.containsKey(name)) {
        Account doctor = new Account(Name = name, Is_Doctor__c = true, Description = 'Ascend Clinics doctor');
        newDoctors.add(doctor);
        doctorsByName.put(name, doctor);
    }
}
insert newDoctors;
System.debug('Doctors created: ' + newDoctors.size() + ', total: ' + doctorsByName.size());

List<SDO_Service_Appointment__c> toLink = new List<SDO_Service_Appointment__c>();
for (SDO_Service_Appointment__c appt : appointments) {
    Account doctor = String.isBlank(appt.Doctor__c) ? null : doctorsByName.get(appt.Doctor__c.trim());
    if (doctor != null && appt.Doctor_Account__c != doctor.Id) {
        toLink.add(new SDO_Service_Appointment__c(Id = appt.Id, Doctor_Account__c = doctor.Id));
    }
}
update toLink;
System.debug('Appointments linked: ' + toLink.size());

// John Smith with Dr. Rao on Tuesday 1 Dec 2026 at 11:00 ET: target for the "doctor already booked" test.
Contact john = [SELECT Id FROM Contact WHERE Patient_ID__c = 'P-10005' LIMIT 1];
upsert new SDO_Service_Appointment__c(
    Name = 'APT-009',
    External_ID__c = 'APT-009',
    Contact__c = john.Id,
    Doctor_Account__c = doctorsByName.get('Dr. Rao').Id,
    Doctor__c = 'Dr. Rao',
    Department__c = 'Cardiology',
    Status__c = 'Scheduled',
    Appointment_Time__c = AC_ClinicRules.toInstant(Date.newInstance(2026, 12, 1), Time.newInstance(11, 0, 0, 0))
) External_ID__c;
System.debug('APT-009 upserted for John Smith with Dr. Rao');
