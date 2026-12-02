/**
 * Question generation: prompt building, response parsing, option shuffle,
 * validation, and cert-overview derivation. Port of claude_client.py and
 * the validation half of worker.py. All lessons from HISTORY.md carry over:
 * flat parallel arrays (never nested objects), exact option counts checked
 * in code, artifact stripping, per-option explanations assembled into
 * feedback AFTER the shuffle, length-bias rejection with least-biased
 * fallback.
 */
public without sharing class CertStudyGenerator {
    /** Unclaimed Ready questions kept per cert. Raised from 5 so fast answerers do not drain the pool. */
    public static final Integer POOL_SIZE = 8;
    public static final Integer MAX_DOMAINS = 12;
    public static final Integer MAX_GROUNDING_CHARS = 60000;
    public static final Integer AVOID_STEMS_LIMIT = 40;
    public static final Integer MIN_FEEDBACK_LENGTH = 100;
    public static final Integer MIN_SENTENCE_LENGTH_FOR_DUPLICATE_CHECK = 15;
    /** Average correct-option length may be at most this multiple of the average wrong-option length (was 1.6 before v0.16.0). */
    public static final Decimal LENGTH_BIAS_MARGIN = 1.15;
    /** Single-answer formats: the correct option may not be the longest by more than this multiple of the longest wrong one. */
    public static final Decimal LONGEST_OPTION_MARGIN = 1.05;
    /** Questions at or above this difficulty get a second, blind model call before they are saved. */
    public static final Integer BLIND_MIN_DIFFICULTY = 4;
    public static final Integer MAX_EXHIBIT_CHARS = 4000;
    public static final String READ_LITERALLY_LABEL = '**Read it literally:**';

    /** v0.16.0 style cycle (10 slots): 3 exhibit, 2 by-the-book, 2 troubleshoot, 1 each of the rest. */
    public static final List<String> STYLE_CYCLE = new List<String>{
        'exhibit', 'by-the-book', 'troubleshoot', 'exhibit', 'root-cause',
        'by-the-book', 'exhibit', 'troubleshoot', 'disqualifier', 'key-consideration'
    };
    /** Styles written under the exam-voice rules; anything else predates v0.16.0. */
    public static final List<String> REALISM_STYLES = new List<String>{
        'exhibit', 'by-the-book', 'troubleshoot', 'root-cause', 'disqualifier', 'key-consideration'
    };
    /** Styles where at least one wrong option should work in practice (the expert trap); logged, not enforced. */
    public static final Set<String> TRAP_STYLES = new Set<String>{ 'by-the-book', 'troubleshoot' };
    /** Distractor types from exam-voice rule 12. */
    public static final Set<String> DISTRACTOR_TYPES = new Set<String>{
        'code', 'heavier-tool', 'legacy', 'violates-constraint', 'wrong-purpose',
        'misstated-behavior', 'impossible', 'mislabeled', 'expert'
    };

    private static final List<String> KEY_LETTERS = new List<String>{ 'A', 'B', 'C', 'D', 'E' };
    private static final List<String> ARTIFACT_MARKERS = new List<String>{
        '</feedback_md>', '</invoke>', '<parameter', '</parameter>',
        '<function_calls>', '</function_calls>', '<invoke'
    };

    public class GeneratedQuestion {
        public String stem = '';
        public List<String> optionKeys = new List<String>();
        public List<String> optionTexts = new List<String>();
        public List<String> correct = new List<String>();
        public String feedbackMd = '';
        public Integer rawOptionCount = 0;
        public Boolean correctKeysValid = true;
        public String format;
        public Integer difficulty;
        public String domain;
        public String style;
        public String readLiterally = '';
        public String optionPattern = 'parallel';
        public Boolean typesProvided = false;
        /** Final option key -> distractor type ("correct" for correct options). */
        public Map<String, String> distractorTypes = new Map<String, String>();
        public List<String> exampleNames = new List<String>();
        /** Blind-check result for admin review; null when no check ran. */
        public Map<String, Object> blind;
        public Boolean blindRejected = false;
    }

    // ---------------------------------------------------------------- rotation

    /** Mixed pool, no per-user ramp: cycles 1-5 (same as worker.py). */
    public static Integer nextDifficulty(Integer total) {
        return nextDifficulty(total, 1);
    }

    /** Same rotation, restricted to minDifficulty..5 (minDifficulty 1 == the full 1-5 cycle). */
    public static Integer nextDifficulty(Integer total, Integer minDifficulty) {
        Integer m = Math.max(1, Math.min(5, minDifficulty == null ? 1 : minDifficulty));
        return m + Math.mod(total, 6 - m);
    }

    /**
     * 10-slot mix: 5 x three-option single ('single3'), 4 x four-option
     * single ('single'), 1 x multi-select. Many Salesforce exams default to
     * three options, so that is the most common format.
     */
    public static String nextFormat(Integer total) {
        Integer slot = Math.mod(total, 10);
        if (slot == 9) return 'multi';
        if (slot == 1 || slot == 4 || slot == 6 || slot == 8) return 'single';
        return 'single3';
    }

    /** Formats a cert's exam really uses (see Cert__c.Format_Mix__c); empty = use the generic mix. */
    public static List<String> formatMix(Cert__c cert) {
        String raw;
        try {
            raw = cert == null ? null : cert.Format_Mix__c;
        } catch (Exception e) {
            raw = null; // field not queried by the caller
        }
        List<String> out = new List<String>();
        if (String.isBlank(raw) || raw.trim().toUpperCase() == 'NONE') return out;
        for (String t : raw.split('\\|')) {
            String f = formatForToken(t.trim());
            if (f != null && !out.contains(f)) out.add(f);
        }
        return out;
    }

    /** Mix token (1of3, 1of4, 2of4, 2of5, 3of5) to the stored Format__c value; null if unknown. */
    public static String formatForToken(String token) {
        String x = token == null ? '' : token.trim().toLowerCase();
        if (x == '1of3') return 'single3';
        if (x == '1of4') return 'single';
        if (x == '2of4' || x == '2of5' || x == '3of5') return x;
        return null;
    }

    /**
     * Format for the Nth generated question of a cert. A single-format exam always uses it. Otherwise
     * the first (most common) format takes 5-6 of every 10 slots and the others share the rest.
     */
    public static String nextFormat(Cert__c cert, Integer total) {
        List<String> mix = formatMix(cert);
        if (mix.isEmpty()) return nextFormat(total);
        if (mix.size() == 1) return mix[0];
        Integer first = mix.size() <= 3 ? 6 : 5;
        Integer slot = Math.mod(total, 10);
        if (slot < first) return mix[0];
        return mix[1 + Math.mod(slot - first, mix.size() - 1)];
    }

    public static Integer optionCount(String format) {
        if (format == 'single3') return 3;
        if (format == 'multi' || format == '2of5' || format == '3of5') return 5;
        return 4; // single, 2of4
    }

    /** Fewest and most correct answers a question of this format may have. */
    public static Integer minCorrect(String format) {
        if (format == 'multi' || format == '2of4' || format == '2of5') return 2;
        if (format == '3of5') return 3;
        return 1;
    }

    public static Integer maxCorrect(String format) {
        if (format == 'multi' || format == '3of5') return 3;
        if (format == '2of4' || format == '2of5') return 2;
        return 1;
    }

    /**
     * Style for the Nth generated question (STYLE_CYCLE). The slot shifts by one every 10 questions so a
     * style is not tied to the same format and difficulty slot (those also cycle on the question count).
     */
    public static String nextStyle(Integer total) {
        Integer t = total == null ? 0 : total;
        return STYLE_CYCLE[Math.mod(t + t / 10, STYLE_CYCLE.size())];
    }

    public static final Integer DOMAIN_CYCLE_LENGTH = 20;

    /**
     * Domain for the Nth generated question, following the exam's official
     * weights (a 35% domain gets ~7 of every 20 questions), interleaved so
     * the same domain doesn't come up in long runs. Null = model chooses.
     */
    public static String nextDomain(Cert__c cert, Integer total) {
        List<String> seq = weightedDomainSequence(domains(cert), DOMAIN_CYCLE_LENGTH);
        if (seq.isEmpty()) return null;
        return seq[Math.mod(total, seq.size())];
    }

    /** Smooth weighted round-robin; missing/zero weights count as 1. */
    public static List<String> weightedDomainSequence(List<Map<String, Object>> doms, Integer length) {
        List<String> seq = new List<String>();
        if (doms == null || doms.isEmpty()) return seq;
        List<String> names = new List<String>();
        List<Decimal> weights = new List<Decimal>();
        Decimal sumW = 0;
        for (Map<String, Object> d : doms) {
            Decimal w = 1;
            try {
                if (d.get('weight_pct') != null) w = Decimal.valueOf(String.valueOf(d.get('weight_pct')));
            } catch (Exception e) {
                w = 1;
            }
            if (w <= 0) w = 1;
            names.add(String.valueOf(d.get('name')));
            weights.add(w);
            sumW += w;
        }
        List<Decimal> current = new List<Decimal>();
        for (Integer i = 0; i < names.size(); i++) current.add(0);
        for (Integer step = 0; step < length; step++) {
            Integer best = 0;
            for (Integer i = 0; i < names.size(); i++) {
                current[i] = current[i] + weights[i];
                if (current[i] > current[best]) best = i;
            }
            current[best] = current[best] - sumW;
            seq.add(names[best]);
        }
        return seq;
    }

    public static List<Map<String, Object>> domains(Cert__c cert) {
        List<Map<String, Object>> out = new List<Map<String, Object>>();
        if (cert == null || String.isBlank(cert.Domains_JSON__c)) return out;
        try {
            for (Object o : (List<Object>) JSON.deserializeUntyped(cert.Domains_JSON__c)) {
                out.add((Map<String, Object>) o);
            }
        } catch (Exception e) {
            return new List<Map<String, Object>>();
        }
        return out;
    }

    // --------------------------------------------------------------- grounding

    /**
     * Primary sources first (labeled PRIMARY SOURCE), then additional, each
     * group shuffled; a random contiguous window if over maxChars so calls
     * do not always see the same prefix.
     */
    /**
     * Overview derivation needs the exam outline, which sits near the top of the
     * primary exam guide -- so: primary sources first, unshuffled, from the start
     * (no random window), then additional sources, truncated at maxChars.
     */
    public static String overviewGrounding(Id certId, Integer maxChars) {
        List<String> sections = new List<String>();
        for (Cert_Resource__c r : [
            SELECT Role__c, Content__c FROM Cert_Resource__c
            WHERE Cert__c = :certId AND Content_Length__c > 0
            ORDER BY Role__c DESC, CreatedDate ASC
        ]) {
            sections.add(r.Content__c.trim());
        }
        String full = String.join(sections, '\n\n');
        return full.length() <= maxChars ? full : full.substring(0, maxChars);
    }

    public static String assembleGrounding(Id certId, Integer maxChars) {
        List<Cert_Resource__c> primary = new List<Cert_Resource__c>();
        List<Cert_Resource__c> additional = new List<Cert_Resource__c>();
        for (Cert_Resource__c r : [
            SELECT URL__c, Role__c, Content__c
            FROM Cert_Resource__c
            WHERE Cert__c = :certId AND Content_Length__c > 0
        ]) {
            if (r.Role__c == 'Primary') {
                primary.add(r);
            } else {
                additional.add(r);
            }
        }
        shuffle(primary);
        shuffle(additional);
        List<Cert_Resource__c> ordered = new List<Cert_Resource__c>(primary);
        ordered.addAll(additional);

        List<String> sections = new List<String>();
        for (Cert_Resource__c r : ordered) {
            if (String.isBlank(r.Content__c)) continue;
            String label = r.Role__c == 'Primary' ? 'PRIMARY SOURCE' : 'ADDITIONAL SOURCE';
            String src = String.isBlank(r.URL__c) ? '(pasted material)' : r.URL__c;
            sections.add('=== ' + label + ': ' + src + ' ===\n' + r.Content__c.trim());
        }
        String full = String.join(sections, '\n\n');
        if (full.length() <= maxChars) return full;
        Integer start = (Integer) Math.floor(Math.random() * (full.length() - maxChars + 1));
        return full.substring(start, start + maxChars);
    }

    // ----------------------------------------------------------------- prompts

    public static String buildQuestionPrompt(
        String certName, String domain, Integer difficulty, String format,
        String style, String grounding, List<String> avoidStems
    ) {
        return buildQuestionPrompt(
            certName, domain, difficulty, format, style, grounding, avoidStems,
            CertStudyExamVoice.pick(optionCount(format), style, CertStudyExamVoice.EXAMPLES_PER_PROMPT)
        );
    }

    /** Style instruction for the prompt; the v0.16.0 styles first, then the older ones (kept for tests and reruns). */
    public static String styleInstruction(String style) {
        if (style == 'exhibit') {
            return 'Write this as an EXHIBIT question (exam-voice rule 15). Put a short artifact (5-25 lines, plain text, no markdown fences or backticks) in "exhibit" and refer to it in the stem ("Refer to the exhibit." or "...shown in the exhibit."). Pick an artifact that fits this exam and domain: for developer and architect exams, Apex, SOQL, a trigger, LWC JavaScript or HTML, a JSON payload, a debug log or an error message; for administrator, consultant and specialist exams, a configuration artifact such as a field list with types, a permission or sharing table, a validation rule or formula, a flow outline, assignment or escalation rule entries, report type settings, a prompt template with merge fields, or Agentforce topic instructions and an action list. Use realistic API names and exact syntax. The question must require reading the exhibit (what happens, what is wrong, what to change), not recalling a definition. Do NOT copy the exhibit into the stem.';
        }
        if (style == 'by-the-book') {
            return 'Write this as a BY-THE-BOOK question (exam-voice rules 9, 16, 17): a requirement where at least two options would work in practice, and the correct one is the documented answer: the lowest rung of the solution ladder, or the narrowest access (least privilege). Include an "expert" or "heavier-tool" distractor that an experienced implementer might prefer but that is more than the stem asks for.';
        }
        if (style == 'troubleshoot') {
            return 'Write this as a TROUBLESHOOTING question (exam-voice rule 22): describe the setup, then the symptom plus one or two facts the role has already confirmed, and where possible a contrast that isolates the variable ("other users with the same permission set can..."). Ask what to check, review or verify FIRST, or what to investigate NEXT. Wrong options are real, valid checks that the confirmed facts rule out or that come later.';
        }
        if (style == 'root-cause') {
            return 'Write this as a MOST LIKELY CAUSE question: describe an unexpected behavior and what has been confirmed, then ask "What is the most likely cause of this issue?" or "What explains this behavior?". Wrong options are real causes of similar symptoms that a stated fact rules out, or plausible misstatements of how the feature works.';
        }
        if (style == 'disqualifier') {
            return 'Write this as a REQUIREMENT WITH A DISQUALIFYING CONSTRAINT (exam-voice rule 23): state the requirement, then one more requirement or stated fact that rules out the most obvious answer (for example a lookup relationship that rules out a roll-up summary). The most obvious answer must be one of the wrong options.';
        }
        if (style == 'key-consideration') {
            return 'Write this as a KEY CONSIDERATION question: "What is a key consideration when [doing X]?" or "What should the [role] consider before [doing X]?". Options are statements about how a feature behaves; exactly the correct number are accurate per Salesforce documentation and the rest are plausible misstatements.';
        }
        if (style == 'scenario-general') {
            return 'Write this as a REALISTIC WORK SCENARIO question: describe a specific situation, request, or problem someone in this role would face, then ask what the correct action/approach is. Do NOT write a plain definition-recall question -- the user should have to apply the concept to the scenario, not just identify a term.';
        }
        if (style == 'scenario-first-action') {
            return 'Write this as a PRIORITIZATION scenario: describe a specific situation, then ask what the FASTEST or FIRST thing to do is -- not just a correct action in the abstract, but the right first/immediate step among several plausible next steps. The wrong options should be things that are eventually reasonable but wrong AS THE FIRST STEP (wrong order, premature, or address a lower-priority concern first).';
        }
        if (style == 'scenario-root-cause') {
            return 'Write this as a ROOT-CAUSE DIAGNOSIS scenario: describe a situation where something went wrong (an error, unexpected behavior, a failed outcome), then ask what the team/client MOST LIKELY did wrong to cause it. The wrong options should be plausible-sounding but incorrect explanations for the same observed symptom.';
        }
        return 'Emphasize terminology precision, framed as a short scenario rather than a bare definition.';
    }

    public static String buildQuestionPrompt(
        String certName, String domain, Integer difficulty, String format,
        String style, String grounding, List<String> avoidStems, List<CertStudyExamVoice.Example> examples
    ) {
        Integer numOptions = optionCount(format);
        String formatInstruction;
        if (format == 'single3') {
            formatInstruction = 'This must be a SINGLE-select question: EXACTLY 3 options, EXACTLY 1 correct answer. Not 2, not 4 -- exactly 3 options.';
        } else if (format == 'single') {
            formatInstruction = 'This must be a SINGLE-select question: EXACTLY 4 options, EXACTLY 1 correct answer. Not 3, not 5 -- exactly 4 options.';
        } else if (format == '2of4' || format == '2of5' || format == '3of5') {
            Integer k = minCorrect(format);
            formatInstruction = 'This must be a MULTI-select question: EXACTLY ' + numOptions + ' options, EXACTLY ' + k
                + ' correct answers (graded all-or-nothing); the stem must end with "Choose ' + k + ' answers."'
                + ' Not ' + (numOptions - 1) + ', not ' + (numOptions + 1) + ' -- exactly ' + numOptions + ' options.';
        } else {
            formatInstruction = 'This must be a MULTI-select question: EXACTLY 5 options, EXACTLY 2 or 3 correct answers (graded all-or-nothing); the stem must end with "Choose 2 answers." or "Choose 3 answers." to match. Not 4, not 6 -- exactly 5 options.';
        }
        String domainInstruction = String.isNotBlank(domain)
            ? 'Focus specifically on the domain/category: ' + domain + '.'
            : 'Choose an appropriate domain from the grounding content below.';

        List<String> lines = new List<String>();
        lines.add('You are writing one practice exam question for the Salesforce certification "' + certName + '".');
        lines.add('');
        lines.add(formatInstruction);
        lines.add(domainInstruction);
        lines.add('Difficulty: ' + difficulty + '/5 (1 = a clear cue and one plainly documented answer, 5 = a subtle cue and options that all work in practice). At every difficulty level, wrong options must be genuinely plausible -- not throwaway distractors -- since real exam feedback on this cert found the actual exam options frequently very close together. At difficulty 4-5 specifically, make the options nearly tied: more than one may seem individually defensible, but exactly one is the MOST correct per the exam content once the stem\'s qualifier and constraints are applied, and its option_explanations entry must explain precisely why that one edges out the other close options.');
        lines.add(styleInstruction(style));
        lines.add('');
        lines.add('=== EXAM VOICE RULES (follow all of them) ===');
        lines.add(CertStudyExamVoice.rules());
        lines.add('=== END EXAM VOICE RULES ===');
        if (examples != null && !examples.isEmpty()) {
            lines.add('');
            lines.add('=== STYLE EXAMPLES: copy the phrasing, structure and option style ONLY. Do NOT reuse their topics, situations, facts or answers. In an example an exhibit is shown inside ``` fences; in your JSON it goes in "exhibit" without fences. ===');
            Integer n = 1;
            for (CertStudyExamVoice.Example e : examples) {
                lines.add('');
                lines.add(CertStudyExamVoice.render(e, n++));
            }
            lines.add('=== END STYLE EXAMPLES ===');
        }
        if (avoidStems != null && !avoidStems.isEmpty()) {
            lines.add('');
            lines.add('Already asked -- cover a DIFFERENT aspect, term, or scenario, not a rephrasing of any of these:');
            for (String s : avoidStems) {
                lines.add('- ' + s.abbreviate(400));
            }
        }
        lines.add('');
        lines.add('Common mistakes to avoid:');
        lines.add('1. Do NOT make the correct option(s) noticeably longer or more detailed than the wrong ones. Code rejects a question whose correct option is the longest by more than 5%, so keep every option within about 15% of the same length.');
        lines.add('2. Do NOT restate, list, or describe the answer options within the stem itself -- the stem presents the scenario or question only.');
        lines.add('3. Each option text must be SHORT: a single phrase or at most one sentence, matching real Salesforce exam options. Put all reasoning in option_explanations, never in the option text.');
        lines.add('4. Keep the stem within exam-voice rule 1: about 40-110 words, not counting an exhibit.');
        lines.add('5. Do NOT write mirror-image options: no two options may be the same statement with terms swapped or reversed (e.g. "X defines A; Y builds B" vs "Y defines A; X builds B"). A swapped pair tells a test-savvy reader the answer is one of the two. Each wrong option must be wrong for a DIFFERENT reason (rule 12), except in a single-slot option set (rule 25).');
        lines.add('');
        lines.add('Ground the question in this exam content (do not invent facts outside it):');
        lines.add('---');
        lines.add(grounding);
        lines.add('---');
        lines.add('');
        lines.add('Respond with ONLY a single JSON object -- no markdown fences, no commentary before or after. Use exactly these keys, all flat (strings or flat arrays of plain strings, no nested objects):');
        lines.add('{');
        lines.add('  "stem": "the question text, without the exhibit",');
        lines.add('  "exhibit": "' + (style == 'exhibit' ? 'the artifact, 5-25 lines, newlines as \\n' : 'empty string unless the question needs an artifact') + '",');
        lines.add('  "option_keys": [exactly ' + numOptions + ' letters, e.g. "A","B",...],');
        lines.add('  "option_texts": [exactly ' + numOptions + ' option texts, same order as option_keys],');
        lines.add('  "correct": [the key(s) of the correct option(s)],');
        lines.add('  "option_explanations": [exactly ' + numOptions + ' explanations, same order as option_keys],');
        lines.add('  "distractor_types": [exactly ' + numOptions + ' entries, same order as option_keys: "correct" for a correct option, otherwise one of ' + String.join(new List<String>(DISTRACTOR_TYPES), ', ') + '],');
        lines.add('  "option_pattern": "parallel" or "single-slot",');
        lines.add('  "read_literally": "one or two sentences naming the cue word(s) in the stem that decide the answer and why the most tempting wrong option loses under a literal reading"');
        lines.add('}');
        lines.add('option_explanations must have one entry per option: for a correct option explain why it is correct; for each wrong option explain specifically why it is wrong, and when it would work in practice say so plainly and name the rule it breaks (solution ladder, least privilege, sequence, or a stated constraint). Each entry is a full, terminology-focused explanation, not a short summary -- it is shown to the user after they answer. Do not begin an explanation with a verdict word like "Correct" or "Incorrect" -- the app adds that label itself.');
        return String.join(lines, '\n');
    }

    /** Second, blind model call (difficulty 4-5): answers the saved question without the key. */
    public static String buildBlindCheckPrompt(String certName, GeneratedQuestion q) {
        List<String> lines = new List<String>();
        lines.add('BLIND REVIEW of one practice question for the Salesforce certification "' + certName + '". You did not write it and you are not told the answer.');
        lines.add('Answer it the way a well-prepared candidate should on the real exam: read the question literally, apply only the constraints it states, and pick the documented, Salesforce-recommended answer (the simplest tool that fully meets the requirement, the narrowest access, the correct sequence). Do not reward unstated considerations.');
        lines.add('');
        lines.add('QUESTION');
        lines.add(q.stem);
        lines.add('');
        for (Integer i = 0; i < q.optionKeys.size(); i++) {
            lines.add(q.optionKeys[i] + '. ' + q.optionTexts[i]);
        }
        lines.add('Choose ' + q.correct.size() + '.');
        lines.add('');
        lines.add('Respond with ONLY a single JSON object, no markdown fences:');
        lines.add('{"answer": [the letter(s) you choose], "deciding_cue": "the word or phrase in the question that decides it, quoted", "workable_options": [letters of every option that would meet the bare requirement in practice, including your answer], "still_tied": true or false, "reason": "one sentence"}');
        lines.add('still_tied is true ONLY if, after applying the qualifier and constraints in the question (first, fastest, least effort, least privilege, without code, real time, and so on), two or more answers remain equally correct. Several workable options that the qualifier separates is normal on this exam and is NOT a tie.');
        lines.add('deciding_cue is empty only if nothing in the question separates your answer from the other options.');
        return String.join(lines, '\n');
    }

    public static Boolean needsBlindCheck(GeneratedQuestion q) {
        return q != null && q.difficulty != null && q.difficulty >= BLIND_MIN_DIFFICULTY;
    }

    /**
     * Null if the blind answer agrees with the key and the question is not truly ambiguous, else the rejection reason.
     * An unreadable reply never blocks a question (the check is logged as "unparsed"). Workable distractors are
     * expected; only (a) a different answer, (b) still tied after the qualifier, or (c) no deciding cue reject.
     */
    public static String blindCheckReason(String raw, GeneratedQuestion q) {
        Map<String, Object> m = parseJsonObject(raw);
        q.blind = new Map<String, Object>();
        if (m == null || !(m.get('answer') instanceof List<Object>)) {
            q.blind.put('verdict', 'unparsed');
            return null;
        }
        List<String> answer = normalizeKeys(asStringList(m.get('answer')));
        answer.sort();
        List<String> key = new List<String>(q.correct);
        key.sort();
        List<String> workable = normalizeKeys(asStringList(m.get('workable_options')));
        Object tiedRaw = m.get('still_tied');
        Boolean tied = (tiedRaw instanceof Boolean && (Boolean) tiedRaw)
            || (tiedRaw instanceof String && ((String) tiedRaw).trim().equalsIgnoreCase('true'));
        String cue = cleanText(asString(m.get('deciding_cue')));
        String why = cleanText(asString(m.get('reason'))).abbreviate(300);
        q.blind.put('answer', answer);
        q.blind.put('cue', cue);
        q.blind.put('workable', workable);
        q.blind.put('tied', tied);
        q.blind.put('reason', why);
        if (TRAP_STYLES.contains(q.style)) {
            Boolean trap = false;
            Set<String> correctSet = new Set<String>(q.correct);
            for (String w : workable) {
                if (!correctSet.contains(w)) trap = true;
            }
            q.blind.put('trap', trap);
        }
        String reason = null;
        if (String.join(answer, ',') != String.join(key, ',')) {
            reason = 'blind check chose ' + String.join(answer, ', ') + ' but the key is ' + String.join(key, ', ') + ': ' + why;
        } else if (tied) {
            reason = 'blind check: still tied after the qualifier: ' + why;
        } else if (String.isBlank(cue)) {
            reason = 'blind check: nothing in the stem decides the answer';
        }
        q.blind.put('verdict', reason == null ? 'pass' : 'reject');
        q.blindRejected = reason != null;
        return reason;
    }

    public static String buildOverviewPrompt(String certName, String grounding) {
        List<String> lines = new List<String>();
        lines.add('Extract the exam overview details for the Salesforce certification "' + certName + '" from its exam guide text below.');
        lines.add('');
        lines.add('Exam guide text:');
        lines.add('---');
        lines.add(grounding);
        lines.add('---');
        lines.add('');
        lines.add('Respond with ONLY a single JSON object, no markdown fences, with exactly these keys:');
        lines.add('{"duration_min": integer, "num_questions": integer, "passing_score": integer percent, "domain_names": [strings], "domain_weights": [numbers, same order as domain_names, summing to ~100]}');
        lines.add('Use the numbers actually stated in the text; only estimate if a field genuinely is not stated.');
        lines.add('domain_names must be the exam\'s TOP-LEVEL weighted sections only -- the outline that carries the official percentage weights (usually 3 to 10 sections, e.g. "Configuration and Setup: 20%"). Do NOT list individual objectives, sub-topics, or bullet points as separate domains. Use the official weights exactly as stated. If the text does NOT state section weights, group the objectives into at most 10 top-level sections and return an EMPTY domain_weights list -- never invent percentages.');
        return String.join(lines, '\n');
    }

    // ----------------------------------------------------------------- parsing

    public static GeneratedQuestion parseQuestion(
        String raw, String format, Integer difficulty, String domain, String style
    ) {
        GeneratedQuestion q = new GeneratedQuestion();
        q.format = format;
        q.difficulty = difficulty;
        q.domain = domain;
        q.style = style;

        Map<String, Object> m = parseJsonObject(raw);
        if (m == null) return q;

        q.stem = cleanText(asString(m.get('stem')));
        List<String> keys = normalizeKeys(asStringList(m.get('option_keys')));
        List<String> texts = asStringList(m.get('option_texts'));
        List<String> expl = asStringList(m.get('option_explanations'));
        Set<String> rawCorrect = new Set<String>(normalizeKeys(asStringList(m.get('correct'))));
        List<String> types = asStringList(m.get('distractor_types'));
        q.readLiterally = cleanText(asString(m.get('read_literally')));
        String pattern = cleanText(asString(m.get('option_pattern'))).toLowerCase();
        if (pattern == 'single-slot') q.optionPattern = pattern;
        String exhibit = cleanExhibit(asString(m.get('exhibit')));
        if (String.isNotBlank(exhibit) && String.isNotBlank(q.stem)) q.stem = placeExhibit(q.stem, exhibit);

        q.rawOptionCount = keys.size();
        q.typesProvided = types.size() == keys.size() && !keys.isEmpty();
        if (keys.size() != texts.size() || keys.size() > KEY_LETTERS.size()) {
            return q; // count mismatch -> fails structural validation
        }
        q.correctKeysValid = new Set<String>(keys).containsAll(rawCorrect);

        Map<String, String> explByKey = new Map<String, String>();
        for (Integer i = 0; i < keys.size() && i < expl.size(); i++) {
            explByKey.put(keys[i], expl[i]);
        }

        // Shuffle which letter lands on which option, then build feedback
        // from per-option explanations using the FINAL letters.
        List<Integer> order = new List<Integer>();
        for (Integer i = 0; i < keys.size(); i++) order.add(i);
        shuffleInts(order);

        List<String> feedbackParts = new List<String>();
        for (Integer n = 0; n < order.size(); n++) {
            Integer i = order[n];
            String newKey = KEY_LETTERS[n];
            String optText = cleanText(texts[i]);
            Boolean isCorrect = rawCorrect.contains(keys[i]);
            q.optionKeys.add(newKey);
            q.optionTexts.add(optText);
            if (isCorrect) q.correct.add(newKey);
            if (q.typesProvided) q.distractorTypes.put(newKey, types[i].trim().toLowerCase());
            String e = explByKey.containsKey(keys[i]) ? stripVerdict(cleanText(explByKey.get(keys[i]))) : '';
            if (String.isNotBlank(e)) {
                feedbackParts.add('**' + newKey + '. ' + optText + '** -- ' + (isCorrect ? 'Correct' : 'Incorrect') + ': ' + e);
            }
        }
        q.feedbackMd = String.join(feedbackParts, '\n\n');
        // After the per-option blocks, so CertStudyController.splitFeedback still matches each option.
        if (String.isNotBlank(q.readLiterally) && String.isNotBlank(q.feedbackMd)) {
            q.feedbackMd += '\n\n' + READ_LITERALLY_LABEL + ' ' + q.readLiterally.replace('\n\n', '\n');
        }
        return q;
    }

    /** Strips markdown fences and outer blank lines from a model-written exhibit, keeping indentation. */
    public static String cleanExhibit(String value) {
        String v = stripArtifacts(value).replace('\r', '').replaceAll('```[A-Za-z]*', '');
        List<String> lines = v.split('\n', -1);
        while (!lines.isEmpty() && String.isBlank(lines[0])) lines.remove(0);
        while (!lines.isEmpty() && String.isBlank(lines[lines.size() - 1])) lines.remove(lines.size() - 1);
        String out = String.join(lines, '\n');
        return out.length() > MAX_EXHIBIT_CHARS ? out.substring(0, MAX_EXHIBIT_CHARS) : out;
    }

    /**
     * Puts the exhibit in a ``` block just before the stem's question sentence (the sentence holding its
     * last "?"), so it reads context, exhibit, question. Displays render the fenced block as code.
     */
    public static String placeExhibit(String stem, String exhibit) {
        String s = stem == null ? '' : stem.trim();
        if (String.isBlank(exhibit) || s.contains('```')) return s;
        String block = '```\n' + exhibit + '\n```';
        Integer qm = s.lastIndexOf('?');
        if (qm < 0) return s + '\n\n' + block;
        Integer cut = Math.max(s.lastIndexOf('. ', qm), s.lastIndexOf('\n', qm));
        if (cut < 0) return block + '\n\n' + s;
        if (s.substring(cut, cut + 1) == '.') cut++;
        return s.substring(0, cut).trim() + '\n\n' + block + '\n\n' + s.substring(cut).trim();
    }

    /** The "Read it literally" note from Feedback_MD__c, or null. */
    public static String readLiterally(String feedback) {
        if (String.isBlank(feedback)) return null;
        Integer i = feedback.indexOf(READ_LITERALLY_LABEL);
        if (i < 0) return null;
        String rest = feedback.substring(i + READ_LITERALLY_LABEL.length());
        Integer stop = rest.indexOf('\n\n');
        return (stop < 0 ? rest : rest.substring(0, stop)).trim();
    }

    /** Stem with exhibit fences removed, for plain-text surfaces (email). */
    public static String stemWithoutFences(String stem) {
        return stem == null ? '' : stem.replaceAll('\n?```\n?', '\n').trim();
    }

    /** Applies derived overview fields to cert; returns false if unparseable. */
    public static Boolean applyOverview(String raw, Cert__c cert) {
        Map<String, Object> m = parseJsonObject(raw);
        if (m == null) return false;
        try {
            cert.Duration_Min__c = toDecimal(m.get('duration_min'));
            cert.Num_Questions__c = toDecimal(m.get('num_questions'));
            cert.Passing_Score__c = toDecimal(m.get('passing_score'));
            List<String> names = asStringList(m.get('domain_names'));
            List<String> weights = asStringList(m.get('domain_weights'));
            // More than this almost always means sub-objectives were listed instead of weighted sections.
            if (names.size() > MAX_DOMAINS) return false;
            List<Map<String, Object>> doms = new List<Map<String, Object>>();
            for (Integer i = 0; i < names.size(); i++) {
                Map<String, Object> d = new Map<String, Object>{ 'name' => names[i] };
                if (i < weights.size()) d.put('weight_pct', toDecimal(weights[i]));
                doms.add(d);
            }
            if (!doms.isEmpty()) cert.Domains_JSON__c = JSON.serialize(doms);
            return true;
        } catch (Exception e) {
            return false;
        }
    }

    // -------------------------------------------------------------- validation

    /** Null if valid except possibly length bias; else the rejection reason. */
    public static String structuralReason(GeneratedQuestion q) {
        Integer expected = optionCount(q.format);
        if (q.rawOptionCount != expected || q.optionKeys.size() != expected) {
            return 'expected ' + expected + ' options, got ' + q.rawOptionCount;
        }
        Integer minC = minCorrect(q.format);
        Integer maxC = maxCorrect(q.format);
        if (q.correct.size() < minC || q.correct.size() > maxC) {
            return 'expected ' + minC + '-' + maxC + ' correct, got ' + q.correct.size();
        }
        if (!q.correctKeysValid) return 'correct keys not a subset of option keys';
        if (String.isBlank(q.stem)) return 'missing stem';
        if (q.feedbackMd.length() < MIN_FEEDBACK_LENGTH) {
            return 'feedback too short after cleanup: ' + q.feedbackMd.length() + ' chars';
        }
        if (hasDuplicateSentence(q.stem)) return 'stem contains a duplicated sentence';
        return null;
    }

    /** Avg correct-option length / avg wrong-option length; null if n/a. */
    public static Decimal lengthBiasRatio(GeneratedQuestion q) {
        Set<String> correctSet = new Set<String>(q.correct);
        Decimal cSum = 0, wSum = 0;
        Integer cN = 0, wN = 0;
        for (Integer i = 0; i < q.optionKeys.size(); i++) {
            Integer len = q.optionTexts[i].length();
            if (correctSet.contains(q.optionKeys[i])) {
                cSum += len;
                cN++;
            } else {
                wSum += len;
                wN++;
            }
        }
        if (cN == 0 || wN == 0 || wSum == 0) return null;
        return (cSum / cN) / (wSum / wN);
    }

    /**
     * Exam-voice checks that make a question unusable even as a fallback: an exhibit question without an
     * exhibit, and (when the model supplied them) distractor types that are missing, unknown, mark a wrong
     * option as correct, or repeat (repeats are allowed in a single-slot option set).
     */
    public static String qualityReason(GeneratedQuestion q) {
        if (q.style == 'exhibit' && (q.stem == null || !q.stem.contains('```'))) return 'exhibit style without an exhibit';
        if (!q.typesProvided) return null;
        Set<String> correctSet = new Set<String>(q.correct);
        Set<String> seen = new Set<String>();
        for (String k : q.optionKeys) {
            if (correctSet.contains(k)) continue;
            String t = q.distractorTypes.get(k);
            if (String.isBlank(t) || t == 'correct') return 'wrong option ' + k + ' is typed as correct or untyped';
            if (!DISTRACTOR_TYPES.contains(t)) return 'unknown distractor type: ' + t.abbreviate(40);
            if (q.optionPattern != 'single-slot' && seen.contains(t)) return 'two wrong options share the distractor type ' + t;
            seen.add(t);
        }
        return null;
    }

    /** Null, or why option lengths give the answer away. */
    public static String lengthReason(GeneratedQuestion q) {
        Decimal ratio = lengthBiasRatio(q);
        if (ratio != null && ratio > LENGTH_BIAS_MARGIN) {
            return 'length bias: correct options ' + ratio.setScale(2) + 'x longer than wrong ones';
        }
        if (q.correct.size() == 1) {
            Integer correctLen = 0;
            Integer longestWrong = 0;
            for (Integer i = 0; i < q.optionKeys.size(); i++) {
                Integer len = q.optionTexts[i].length();
                if (q.optionKeys[i] == q.correct[0]) correctLen = len;
                else longestWrong = Math.max(longestWrong, len);
            }
            if (longestWrong > 0 && correctLen > longestWrong * LONGEST_OPTION_MARGIN) {
                return 'length bias: correct option is the longest (' + correctLen + ' vs ' + longestWrong + ' chars)';
            }
        }
        return null;
    }

    public static String validityReason(GeneratedQuestion q) {
        String reason = structuralReason(q);
        if (reason != null) return reason;
        reason = qualityReason(q);
        if (reason != null) return reason;
        return lengthReason(q);
    }

    /** Safe to keep as the least-biased fallback: everything passes except option length. */
    public static Boolean fallbackEligible(GeneratedQuestion q) {
        return q != null && structuralReason(q) == null && qualityReason(q) == null && !q.blindRejected;
    }

    public static Boolean hasDuplicateSentence(String value) {
        if (String.isBlank(value)) return false;
        Set<String> seen = new Set<String>();
        for (String s : value.split('(?<=[.?!])\\s+')) {
            String t = s.trim();
            if (t.length() < MIN_SENTENCE_LENGTH_FOR_DUPLICATE_CHECK) continue;
            if (seen.contains(t)) return true;
            seen.add(t);
        }
        return false;
    }

    public static Question__c toRecord(GeneratedQuestion q, Id certId) {
        List<Map<String, String>> options = new List<Map<String, String>>();
        for (Integer i = 0; i < q.optionKeys.size(); i++) {
            options.add(new Map<String, String>{ 'key' => q.optionKeys[i], 'text' => q.optionTexts[i] });
        }
        return new Question__c(
            Cert__c = certId,
            Domain__c = q.domain == null ? null : q.domain.abbreviate(255),
            Difficulty__c = q.difficulty,
            Format__c = q.format,
            Style__c = q.style,
            Stem__c = q.stem.abbreviate(32768),
            Options_JSON__c = JSON.serialize(options),
            Correct_JSON__c = JSON.serialize(q.correct),
            Feedback_MD__c = q.feedbackMd.abbreviate(131072),
            Generation_Meta_JSON__c = JSON.serialize(meta(q)).abbreviate(32768),
            Status__c = 'Ready'
        );
    }

    /** Admin review data saved with each generated question. */
    public static Map<String, Object> meta(GeneratedQuestion q) {
        Map<String, Object> m = new Map<String, Object>{
            'rules' => CertStudyExamVoice.rulesVersion(),
            'option_pattern' => q.optionPattern,
            'examples' => q.exampleNames,
            'has_exhibit' => q.stem != null && q.stem.contains('```'),
            'has_read_literally' => String.isNotBlank(q.readLiterally)
        };
        if (q.typesProvided) m.put('distractor_types', q.distractorTypes);
        m.put('blind', q.blind == null ? (Object) new Map<String, Object>{ 'verdict' => 'not run' } : (Object) q.blind);
        return m;
    }

    // ----------------------------------------------------------------- helpers

    public static String stripArtifacts(String value) {
        if (value == null) return '';
        Integer earliest = value.length();
        for (String marker : ARTIFACT_MARKERS) {
            Integer idx = value.indexOf(marker);
            if (idx != -1 && idx < earliest) earliest = idx;
        }
        return value.substring(0, earliest);
    }

    /** Drops a leading "Correct." / "Incorrect:" etc. -- the feedback line already carries the label. */
    public static String stripVerdict(String value) {
        if (value == null) return '';
        return value.replaceFirst('(?i)^\\s*(correct|incorrect|wrong|right)\\s*[.!:\\-]*\\s+', '');
    }

    private static String cleanText(String value) {
        return stripArtifacts(value).trim();
    }

    /** Tolerates fences/commentary: parses from first { to last }. */
    public static Map<String, Object> parseJsonObject(String raw) {
        if (String.isBlank(raw)) return null;
        Integer s = raw.indexOf('{');
        Integer e = raw.lastIndexOf('}');
        if (s < 0 || e <= s) return null;
        try {
            return (Map<String, Object>) JSON.deserializeUntyped(raw.substring(s, e + 1));
        } catch (Exception ex) {
            return null;
        }
    }

    private static String asString(Object o) {
        return o == null ? '' : String.valueOf(o);
    }

    private static List<String> asStringList(Object o) {
        List<String> out = new List<String>();
        if (o instanceof List<Object>) {
            for (Object item : (List<Object>) o) {
                if (item != null) out.add(String.valueOf(item));
            }
        }
        return out;
    }

    private static List<String> normalizeKeys(List<String> keys) {
        List<String> out = new List<String>();
        for (String k : keys) out.add(k.trim().toUpperCase());
        return out;
    }

    private static Decimal toDecimal(Object o) {
        if (o == null) return null;
        return Decimal.valueOf(String.valueOf(o).trim());
    }

    private static void shuffle(List<SObject> items) {
        for (Integer i = items.size() - 1; i > 0; i--) {
            Integer j = (Integer) Math.floor(Math.random() * (i + 1));
            SObject tmp = items[i];
            items[i] = items[j];
            items[j] = tmp;
        }
    }

    private static void shuffleInts(List<Integer> items) {
        for (Integer i = items.size() - 1; i > 0; i--) {
            Integer j = (Integer) Math.floor(Math.random() * (i + 1));
            Integer tmp = items[i];
            items[i] = items[j];
            items[j] = tmp;
        }
    }
}
