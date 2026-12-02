/**
 * Background top-up for one cert's shared question pool (port of
 * worker.py's top_up_cert_pool). Generation never happens in a user's
 * request: actions only claim Ready rows and call requestTopUp().
 *
 * One model call per job (callout time limits), chaining itself until the
 * pool holds POOL_SIZE unclaimed Ready rows or no active session needs the
 * cert. Cert__c.Top_Up_Started_At__c is the per-cert lock (replaces the
 * Postgres advisory lock); a lock older than LOCK_STALE_MINUTES is treated
 * as abandoned. The hourly CertStudyScheduler restarts any stalled chain.
 */
public without sharing class CertStudyPoolJob implements Queueable, Database.AllowsCallouts {
    public static final Integer MAX_ATTEMPTS = 5;
    public static final Integer LOCK_STALE_MINUTES = 15;
    /**
     * Trial/Developer Edition orgs cap chained Queueables at depth 5. Each
     * chain is started with this explicit max; at the cap the job stops
     * cleanly and schedules a one-off CertStudyScheduler run ~1 minute out,
     * which starts a fresh chain.
     */
    public static final Integer MAX_CHAIN_DEPTH = 5;
    public static final String RESTART_JOB_PREFIX = 'Cert Study restart ';
    /**
     * Top-up chains allowed to run at once, org-wide. A burst of parallel model
     * calls (e.g. a learner picking a dozen cold certs) made the Models API fail
     * for every cert at once; finished chains start the next waiting cert instead.
     */
    @TestVisible
    private static Integer maxConcurrent = 3;
    /** A cert that gave up after repeated failures is not retried for this long. */
    public static final Integer FAILURE_COOLDOWN_MIN = 10;
    /** A failed model call is retried by a delayed job, not immediately. */
    public static final Integer RETRY_DELAY_MIN = 1;

    @TestVisible
    private static Boolean forceAtMaxDepth = false;

    private Id certId;
    private Integer attempt = 0;
    private CertStudyGenerator.GeneratedQuestion fallback;
    private Decimal fallbackRatio;
    private Boolean modelFailed = false; // this run's model call failed (retry later, don't hammer)

    public CertStudyPoolJob(Id certId) {
        this.certId = certId;
    }

    /** Test hook: exercise the platform-event path instead of the direct call. */
    @TestVisible
    private static Boolean useEventInTest = false;

    /**
     * Learner-facing entry point: publishes Cert_Study_TopUp__e so generation runs
     * as the event subscriber's user, not the learner. Falls back to a direct call
     * if publishing fails, and in tests unless useEventInTest is set.
     */
    public static void requestTopUpAsync(Set<String> certCodes) {
        if (certCodes == null || certCodes.isEmpty()) return;
        if (Test.isRunningTest() && !useEventInTest) {
            requestTopUp(certCodes);
            return;
        }
        String joined = String.join(new List<String>(certCodes), ';');
        if (joined.length() > 255) {
            requestTopUp(certCodes);
            return;
        }
        Database.SaveResult sr = EventBus.publish(new Cert_Study_TopUp__e(Cert_Codes__c = joined));
        if (!sr.isSuccess()) requestTopUp(certCodes);
    }

    /**
     * Pool below target overall; or, only when a session asked for it, too few hard-enough rows (minimum
     * difficulty) or too few rows in a weak domain (weak-area focus).
     */
    private static Boolean needsTopUp(
        Id certId, String certCode, Map<Id, Integer> readyByCert, Boolean anyHighMin, Boolean anyFocus
    ) {
        Integer target = CertStudyService.poolTarget(certId);
        Integer ready = readyByCert.containsKey(certId) ? readyByCert.get(certId) : 0;
        if (ready < target) return true;
        if (anyHighMin && CertStudyService.unmetMinDifficulty(certId, target) != null) return true;
        return anyFocus && CertStudyService.focusDomainNeeded(certId, certCode) != null;
    }

    /** Start a job chain for each cert that has content, needs questions, and is not already locked. */
    public static void requestTopUp(Set<String> certCodes) {
        if (certCodes == null || certCodes.isEmpty()) return;
        DateTime staleBefore = DateTime.now().addMinutes(-LOCK_STALE_MINUTES);
        DateTime cooldownBefore = DateTime.now().addMinutes(-FAILURE_COOLDOWN_MIN);

        // Concurrency cap: only start chains while fewer than maxConcurrent are running.
        Integer running = [SELECT COUNT() FROM Cert__c WHERE Top_Up_Started_At__c > :staleBefore];
        Integer slots = maxConcurrent - running;
        if (slots <= 0) return;

        Map<Id, Integer> readyByCert = new Map<Id, Integer>();
        for (AggregateResult ar : [
            SELECT Cert__c certId, COUNT(Id) n
            FROM Question__c
            WHERE Status__c = 'Ready' AND Study_Session__c = null AND Cert__r.Cert_Code__c IN :certCodes
            GROUP BY Cert__c
        ]) {
            readyByCert.put((Id) ar.get('certId'), (Integer) ar.get('n'));
        }

        // Only pay for per-difficulty counts when someone actually asked for a minimum above 1.
        Boolean anyHighMin = [
            SELECT COUNT() FROM Study_Session__c
            WHERE Status__c = 'Active' AND Mode__c = 'Practice' AND Min_Difficulty__c > 1
        ] > 0;
        Boolean anyFocus = [
            SELECT COUNT() FROM Study_Session__c
            WHERE Status__c = 'Active' AND Mode__c = 'Practice' AND Focus_Weak_Areas__c = true
        ] > 0;

        // Cheap unlocked pre-check first, so a learner's turn never waits on a
        // row lock held by a running generation job for the same cert.
        Set<Id> candidates = new Set<Id>();
        for (Cert__c c : [
            SELECT Id, Cert_Code__c, Top_Up_Started_At__c, Grounding_Chars__c, Last_Failure_At__c
            FROM Cert__c
            WHERE Cert_Code__c IN :certCodes
        ]) {
            if (c.Grounding_Chars__c == null || c.Grounding_Chars__c == 0) continue;
            if (c.Top_Up_Started_At__c != null && c.Top_Up_Started_At__c > staleBefore) continue;
            if (c.Last_Failure_At__c != null && c.Last_Failure_At__c > cooldownBefore) continue;
            if (!needsTopUp(c.Id, c.Cert_Code__c, readyByCert, anyHighMin, anyFocus)) continue;
            candidates.add(c.Id);
        }
        if (candidates.isEmpty()) return;

        List<Cert__c> toStart = new List<Cert__c>();
        for (Cert__c c : [
            SELECT Id, Cert_Code__c, Top_Up_Started_At__c, Is_Aggregate__c, Grounding_Chars__c
            FROM Cert__c
            WHERE Id IN :candidates
            FOR UPDATE
        ]) {
            if (c.Grounding_Chars__c == null || c.Grounding_Chars__c == 0) continue;
            if (c.Top_Up_Started_At__c != null && c.Top_Up_Started_At__c > staleBefore) continue;
            if (!needsTopUp(c.Id, c.Cert_Code__c, readyByCert, anyHighMin, anyFocus)) continue;
            if (toStart.size() >= slots) break;
            if (Limits.getQueueableJobs() + toStart.size() >= Limits.getLimitQueueableJobs()) break;
            c.Top_Up_Started_At__c = DateTime.now();
            toStart.add(c);
        }
        if (toStart.isEmpty()) return;
        update toStart;
        for (Cert__c c : toStart) {
            AsyncOptions opts = new AsyncOptions();
            opts.MaximumQueueableStackDepth = MAX_CHAIN_DEPTH;
            System.enqueueJob(new CertStudyPoolJob(c.Id), opts);
        }
    }

    public void execute(QueueableContext ctx) {
        Cert__c cert = [
            SELECT Id, Name, Cert_Code__c, Domains_JSON__c, Overview_Derived_At__c,
                Duration_Min__c, Num_Questions__c, Passing_Score__c, Last_Generation_Error__c, Format_Mix__c
            FROM Cert__c
            WHERE Id = :certId
        ];
        Boolean chain = false;
        try {
            chain = runOnce(cert);
        } catch (Exception e) {
            cert.Last_Generation_Error__c = (DateTime.now().format() + ' ' + e.getTypeName() + ': ' + e.getMessage()).abbreviate(32000);
            // Typically a Models API callout failure (overview derivation): retry later, a few times.
            attempt++;
            if (attempt < MAX_ATTEMPTS) {
                chain = true;
                modelFailed = true;
            } else {
                attempt = 0;
                chain = false;
                cert.Last_Failure_At__c = DateTime.now();
            }
        }
        Boolean restartLater = false;
        if (chain && atMaxDepth()) {
            chain = false;
            restartLater = true;
        }
        cert.Top_Up_Started_At__c = chain ? DateTime.now() : null;
        update cert;

        if (chain && !Test.isRunningTest()) {
            CertStudyPoolJob next = new CertStudyPoolJob(certId);
            next.attempt = attempt;
            next.fallback = fallback;
            next.fallbackRatio = fallbackRatio;
            try {
                if (modelFailed) {
                    // Back off: a failed call retries after a delay instead of burning every attempt at once.
                    AsyncOptions retry = new AsyncOptions();
                    retry.MinimumQueueableDelayInMinutes = RETRY_DELAY_MIN;
                    System.enqueueJob(next, retry);
                } else {
                    System.enqueueJob(next);
                }
            } catch (AsyncException e) {
                // Depth limit we could not detect up front: release the lock so the restart can claim it.
                update new Cert__c(Id = certId, Top_Up_Started_At__c = null);
                restartLater = true;
            }
        }
        if (restartLater) scheduleRestart();

        // A chain that ended normally frees a slot: start the next waiting cert (the
        // failure cooldown keeps a cert that just gave up from being retried right away).
        if (!chain && !restartLater && !Test.isRunningTest()) {
            try {
                requestTopUp(CertStudyService.activeCertCodes());
            } catch (Exception e) {
                // Best effort; the hourly scheduler picks up anything missed.
            }
        }
    }

    private static Boolean atMaxDepth() {
        if (forceAtMaxDepth) return true;
        Integer depth = AsyncInfo.getCurrentQueueableStackDepth();
        return depth != null && depth >= MAX_CHAIN_DEPTH;
    }

    /** One-off CertStudyScheduler run in ~1 minute, unless one is already pending. */
    @TestVisible
    private static void scheduleRestart() {
        String pattern = RESTART_JOB_PREFIX + '%';
        Integer pending = [
            SELECT COUNT() FROM CronTrigger
            WHERE CronJobDetail.Name LIKE :pattern AND NextFireTime != null
        ];
        if (pending > 0) return;
        DateTime t = DateTime.now().addMinutes(1);
        String cron = t.second() + ' ' + t.minute() + ' ' + t.hour() + ' ' + t.day() + ' ' + t.month() + ' ? ' + t.year();
        System.schedule(RESTART_JOB_PREFIX + t.getTime(), cron, new CertStudyScheduler());
    }

    /** One unit of work. Returns true if another job should follow. All callouts happen before any DML. */
    @TestVisible
    private Boolean runOnce(Cert__c cert) {
        modelFailed = false;
        if (!CertStudyService.isCertNeeded(cert.Id)) return false;

        String grounding = CertStudyGenerator.assembleGrounding(cert.Id, CertStudyGenerator.MAX_GROUNDING_CHARS);
        if (String.isBlank(grounding)) {
            cert.Last_Generation_Error__c = 'No resource content for this cert -- add Cert Resource text.';
            return false;
        }

        // First use: derive duration / question count / passing score / domains, once.
        if (cert.Overview_Derived_At__c == null) {
            String raw = CertStudyLlm.get().generate(CertStudyGenerator.buildOverviewPrompt(
                cert.Name, CertStudyGenerator.overviewGrounding(cert.Id, CertStudyGenerator.MAX_GROUNDING_CHARS)
            ));
            if (!CertStudyGenerator.applyOverview(raw, cert)) {
                cert.Last_Generation_Error__c = 'Could not parse cert overview; generating without domain rotation.';
            }
            cert.Overview_Derived_At__c = DateTime.now();
            return true;
        }

        Integer target = CertStudyService.poolTarget(cert.Id);
        // Pool is mixed difficulty; a session's minimum difficulty needs its own
        // claimable depth, so the Ready pool can grow beyond POOL_SIZE.
        Integer minDifficulty = CertStudyService.unmetMinDifficulty(cert.Id, target);
        // Weak-area focus: a learner's weakest domain is short of ready questions, so generate for it.
        String focusDomain = CertStudyService.focusDomainNeeded(cert.Id, cert.Cert_Code__c);
        if (minDifficulty == null && focusDomain == null) return false;

        Integer total = [SELECT COUNT() FROM Question__c WHERE Cert__c = :cert.Id];
        Integer difficulty = CertStudyGenerator.nextDifficulty(total, minDifficulty == null ? 1 : minDifficulty);
        String format = CertStudyGenerator.nextFormat(cert, total);
        String style = CertStudyGenerator.nextStyle(total);
        String domain = focusDomain != null ? focusDomain : CertStudyGenerator.nextDomain(cert, total);

        List<String> avoidStems = new List<String>();
        Integer avoidLimit = CertStudyGenerator.AVOID_STEMS_LIMIT;
        for (Question__c q : [
            SELECT Stem__c FROM Question__c WHERE Cert__c = :cert.Id
            ORDER BY CreatedDate DESC LIMIT :avoidLimit
        ]) {
            if (String.isNotBlank(q.Stem__c)) avoidStems.add(q.Stem__c);
        }

        List<CertStudyExamVoice.Example> examples = CertStudyExamVoice.pick(
            CertStudyGenerator.optionCount(format), style, CertStudyExamVoice.EXAMPLES_PER_PROMPT
        );
        String prompt = CertStudyGenerator.buildQuestionPrompt(
            cert.Name, domain, difficulty, format, style, grounding, avoidStems, examples
        );

        CertStudyGenerator.GeneratedQuestion candidate = null;
        String reason;
        try {
            String raw = CertStudyLlm.get().generate(prompt);
            candidate = CertStudyGenerator.parseQuestion(raw, format, difficulty, domain, style);
            candidate.exampleNames = CertStudyExamVoice.names(examples);
            reason = CertStudyGenerator.validityReason(candidate);
        } catch (Exception e) {
            reason = 'model call failed: ' + e.getMessage();
            modelFailed = true;
        }
        // Difficulty 4-5: a blind second call must agree with the key and find a deciding cue. A failed or
        // unreadable check never blocks the question; workable distractors are expected, not a tie.
        if (reason == null && CertStudyGenerator.needsBlindCheck(candidate)) {
            try {
                String check = CertStudyLlm.get().generate(CertStudyGenerator.buildBlindCheckPrompt(cert.Name, candidate));
                reason = CertStudyGenerator.blindCheckReason(check, candidate);
            } catch (Exception e) {
                candidate.blind = new Map<String, Object>{ 'verdict' => 'error', 'reason' => String.valueOf(e.getMessage()).abbreviate(200) };
            }
        }

        CertStudyGenerator.GeneratedQuestion toInsert = null;
        if (reason == null) {
            toInsert = candidate;
        } else {
            attempt++;
            cert.Last_Generation_Error__c = (DateTime.now().format() + ' attempt ' + attempt + '/' + MAX_ATTEMPTS + ' rejected: ' + reason).abbreviate(32000);
            // Only "fine except option length" is safe as a fallback (never a blind-check rejection).
            if (CertStudyGenerator.fallbackEligible(candidate)) {
                Decimal ratio = CertStudyGenerator.lengthBiasRatio(candidate);
                if (ratio != null && (fallback == null || ratio < fallbackRatio)) {
                    fallback = candidate;
                    fallbackRatio = ratio;
                }
            }
            if (attempt >= MAX_ATTEMPTS) {
                if (fallback == null) {
                    attempt = 0;
                    cert.Last_Failure_At__c = DateTime.now(); // cooldown before anything retries this cert
                    return false; // give up this cycle; the scheduler or a later claim retries
                }
                toInsert = fallback;
            }
        }

        if (toInsert == null) return true; // retry the same slot

        insert CertStudyGenerator.toRecord(toInsert, cert.Id);
        if (reason == null) {
            cert.Last_Generation_Error__c = null;
            cert.Last_Failure_At__c = null;
        }
        attempt = 0;
        fallback = null;
        fallbackRatio = null;
        return CertStudyService.unmetMinDifficulty(cert.Id, target) != null
            || CertStudyService.focusDomainNeeded(cert.Id, cert.Cert_Code__c) != null;
    }
}
