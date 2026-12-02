// v0.16.0: retires questions written before the exam-voice rules, so learners get the new style.
// DRY RUN by default: prints counts per cert and changes nothing. Set APPLY = true to retire.
//   - Ready, unclaimed originals (pool)          -> Retired, so generation refills the pool in the new style
//   - Answered originals (reused for other learners when a pool is empty) -> Retired, so they stop being reused
// Learners' history is untouched: Answer__c rows still point at the retired questions.
// Reversible: the previous status is saved in Generation_Meta_JSON__c. Set UNDO = true (with APPLY = true)
// to put them back. Runs up to 9000 rows per call; rerun until it reports 0.
// Run from salesforce/:  sf apex run --file scripts/apex/retire_pre_realism.apex --target-org certstudy
Boolean APPLY = true; // set back to false after the v0.16.0 run
Boolean UNDO = false;

List<String> styles = CertStudyGenerator.REALISM_STYLES;
List<Question__c> rows;
if (UNDO) {
    rows = [
        SELECT Id, Cert__r.Name, Status__c, Generation_Meta_JSON__c FROM Question__c
        WHERE Status__c = 'Retired' AND Legacy_Id__c = null AND Source_Question__c = null
            AND (Style__c = null OR Style__c NOT IN :styles)
        LIMIT 9000
    ];
} else {
    rows = [
        SELECT Id, Cert__r.Name, Status__c, Generation_Meta_JSON__c FROM Question__c
        WHERE Source_Question__c = null
            AND (Style__c = null OR Style__c NOT IN :styles)
            AND ((Status__c = 'Ready' AND Study_Session__c = null) OR Status__c = 'Answered')
        LIMIT 9000
    ];
}

Map<String, Integer> byCert = new Map<String, Integer>();
List<Question__c> toUpdate = new List<Question__c>();
for (Question__c q : rows) {
    String label = (q.Cert__r == null ? '(no cert)' : q.Cert__r.Name) + ' / ' + q.Status__c;
    if (UNDO) {
        String prior;
        try {
            Map<String, Object> m = (Map<String, Object>) JSON.deserializeUntyped(q.Generation_Meta_JSON__c);
            prior = (String) m.get('retired_v016_from');
        } catch (Exception e) {
            prior = null;
        }
        if (prior == null) continue; // retired for another reason; leave it
        q.Status__c = prior;
        q.Generation_Meta_JSON__c = null;
    } else {
        q.Generation_Meta_JSON__c = JSON.serialize(new Map<String, Object>{ 'retired_v016_from' => q.Status__c });
        q.Status__c = 'Retired';
    }
    toUpdate.add(q);
    byCert.put(label, (byCert.containsKey(label) ? byCert.get(label) : 0) + 1);
}
List<String> labels = new List<String>(byCert.keySet());
labels.sort();
for (String l : labels) System.debug('RETIRE>> ' + byCert.get(l) + '  ' + l);
if (APPLY && !toUpdate.isEmpty()) update toUpdate;
System.debug('RETIRE>> ' + (APPLY ? (UNDO ? 'RESTORED ' : 'RETIRED ') : 'DRY RUN, would change ') + toUpdate.size()
    + (rows.size() == 9000 ? ' (limit reached: run again)' : ''));
