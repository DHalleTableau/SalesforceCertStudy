@IsTest
private class CertStudyTrendTest {
    private static Cert__c cert() {
        Cert__c c = new Cert__c(Name = 'Trend Cert', Cert_Code__c = 'TREND-1', Passing_Score__c = 65,
            Domains_JSON__c = '[{"name":"Agents","weight_pct":50},{"name":"Prompts","weight_pct":50}]');
        insert c;
        return c;
    }

    private static Study_Goal__c attempt(Cert__c c, Date taken, String status, String scoresJson) {
        Study_Goal__c g = new Study_Goal__c(
            User__c = UserInfo.getUserId(), Cert__c = c.Id, Exam_Date__c = taken, Outcome_Recorded_On__c = taken,
            Status__c = status, Section_Scores_JSON__c = scoresJson
        );
        insert g;
        return g;
    }

    @IsTest
    static void trendOrdersAttemptsAndMeasuresTheLatestChange() {
        Cert__c c = cert();
        // inserted newest first on purpose: the trend must still be oldest first
        attempt(c, Date.newInstance(2026, 10, 20), 'Not passed',
            '[{"name":"Agent Design","pct":70,"domain":"Agents"},{"name":"Prompt Work","pct":60,"domain":"Prompts"},{"name":"Extra Topic","pct":55,"domain":null}]');
        attempt(c, Date.newInstance(2026, 9, 1), 'Not passed',
            '[{"name":"Agent Design","pct":50,"domain":"Agents"},{"name":"Prompt Work","pct":62,"domain":"Prompts"}]');
        attempt(c, Date.newInstance(2026, 11, 1), 'Passed', null); // no scores: left out

        CertStudyService.Trend t = CertStudyService.scoreTrend(UserInfo.getUserId(), 'TREND-1');
        System.assertEquals(2, t.attempts.size());
        System.assertEquals(Date.newInstance(2026, 9, 1), t.attempts[0].takenOn);
        System.assertEquals(3, t.sections.size());
        Map<String, CertStudyService.TrendSection> byName = new Map<String, CertStudyService.TrendSection>();
        for (CertStudyService.TrendSection s : t.sections) byName.put(s.name, s);
        System.assertEquals(20, byName.get('Agents').change);
        System.assertEquals(-2, byName.get('Prompts').change);
        System.assertEquals(null, byName.get('Extra Topic').pcts[0], 'not reported on the first attempt');
        System.assertEquals(55, byName.get('Extra Topic').pcts[1]);
        System.assertEquals(null, byName.get('Extra Topic').change, 'only one reading, so no change');
        System.assertEquals(65, t.passingScore);
    }

    @IsTest
    static void unreadableScoresAreSkippedAndBadCertsRejected() {
        Cert__c c = cert();
        attempt(c, Date.newInstance(2026, 9, 1), 'Not passed', 'not json');
        System.assertEquals(0, CertStudyService.scoreTrend(UserInfo.getUserId(), 'TREND-1').attempts.size());
        try {
            CertStudyService.scoreTrend(UserInfo.getUserId(), 'NOPE');
            System.assert(false, 'unknown cert should throw');
        } catch (CertStudyService.ServiceException e) {
            System.assert(e.getMessage().contains('not found'));
        }
    }

    @IsTest
    static void controllerLabelsAttemptsAndFlagsDirection() {
        Cert__c c = cert();
        attempt(c, Date.newInstance(2026, 9, 1), 'Not passed',
            '[{"name":"Agent Design","pct":50,"domain":"Agents"},{"name":"Prompt Work","pct":62,"domain":"Prompts"}]');
        attempt(c, Date.newInstance(2026, 10, 20), 'Not passed',
            '[{"name":"Agent Design","pct":70,"domain":"Agents"},{"name":"Prompt Work","pct":62,"domain":"Prompts"}]');
        CertStudyController.TrendView v = CertStudyController.getScoreTrend('TREND-1');
        System.assertEquals(2, v.attempts.size());
        System.assert(v.attempts[0].label.startsWith('Attempt 1'));
        Map<String, CertStudyController.TrendSectionView> byName = new Map<String, CertStudyController.TrendSectionView>();
        for (CertStudyController.TrendSectionView s : v.sections) byName.put(s.name, s);
        System.assertEquals('up', byName.get('Agents').direction);
        System.assertEquals('+20 points', byName.get('Agents').changeText);
        System.assertEquals('same', byName.get('Prompts').direction);
        System.assertEquals(true, byName.get('Agents').cells[0].belowPass);
        System.assertEquals(false, byName.get('Agents').cells[1].belowPass);
        System.assertEquals('50%', byName.get('Agents').cells[0].text);
        try {
            CertStudyController.getScoreTrend('NOPE');
            System.assert(false, 'should throw');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }
}
