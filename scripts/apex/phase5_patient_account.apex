// Phase 5 fix: Contacts with no Account are private to their owner, so the Einstein Agent User
// could not see the sample patients and every verification failed. Parent them to a shared
// business Account so they follow the Account sharing model (internally Read/Write).

final String ACCOUNT_NAME = 'Ascend Clinics Patients';

List<Account> existing = [SELECT Id FROM Account WHERE Name = :ACCOUNT_NAME LIMIT 1];
Account patients;
if (existing.isEmpty()) {
    patients = new Account(Name = ACCOUNT_NAME, Description = 'Container account for Ascend Clinics sample patients (Squad 3, V3 Healthcare).');
    insert patients;
} else {
    patients = existing[0];
}

List<Contact> toLink = [
    SELECT Id FROM Contact
    WHERE Patient_ID__c != null AND Patient_ID__c LIKE 'P-%' AND AccountId = null
];
for (Contact c : toLink) {
    c.AccountId = patients.Id;
}
update toLink;

System.debug('Linked ' + toLink.size() + ' patients to ' + ACCOUNT_NAME + ' (' + patients.Id + ').');
