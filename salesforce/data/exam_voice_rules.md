# Exam voice rules (DRAFT v3, Dec 2, 2026)

Sources: Daniel's generic style guide + 8 look-alikes (batch 1), 10 Gemini
3-option look-alikes with "gotcha" notes (batch 2), 25 ChatGPT look-alikes
(batch 3; Daniel prefers its stems over its options), Daniel's exam-day
findings (wording mismatch, expert trap, code/field share). More batches may
follow. v1 and v2 accepted Dec 2; v3 adds rules 22-25 and edits 1, 3, 4, 6,
12 (pending review).

Approved and built Dec 2 (v0.16.0): the RULES block is stored in Custom Metadata
(Exam_Voice.Rules_v3, via scripts/build_exam_voice_mdt.py) and inserted verbatim
into every question-generation prompt. Per-cert formats still come
from `Cert__c.Format_Mix__c` (e.g. Agentforce Specialist is 1-of-3).

---- RULES (inserted into the prompt) ----

WRITE IN THE VOICE OF A REAL SALESFORCE CERTIFICATION EXAM.

Stem
1. Three-part formula: (a) context: a fictional company and what it currently
   has configured; (b) the requirement or problem; (c) one standard question
   sentence. Usually 3-6 sentences, 40-110 words (exhibit excluded).
   Troubleshooting questions may use two short paragraphs: the setup, then
   the symptom plus what has already been checked (rule 22).
2. Companies: rotate Universal Containers (UC), Cloud Kicks, Northern Trail
   Outfitters (NTO), Ursa Major Solar, AW Computing, Coral Cloud Resorts. Use
   the abbreviation only after the full name.
3. The role matches the exam's title, written generically and in lower case
   after the first mention: "the administrator", "an app builder", "the
   Agentforce specialist", "the consultant", "the developer". Other people
   are described by job ("a sales representative", "the support manager"),
   never by personal name.
4. End with one standard question sentence (adapt role, object, goal):
   - Which solution should the [role] recommend to meet this requirement?
   - What should the [role] do to resolve this issue?
   - What is the most likely cause of this issue?
   - Which feature should the [role] use to [goal]?
   - What should the [role] check first?  /  What should the [role] do first?
   - What should the [role] review first?  /  ...verify first?
   - What should the [role] investigate next?
   - What explains [the observed behavior]?
   - How should the [role] meet this requirement?
   - Which configuration should the [role] implement?
   - Which change should the [role] make to the [component]?
   - Which [tool] should the [role] choose to [optimize X]?
   - What should the [role] do to resolve the issue without [constraint]?
   - What is a key consideration when [doing X]?
   - Which [N] actions should the [role] take to meet this requirement? Choose [N] answers.
   The deciding constraint may sit in the question sentence itself
   ("...to optimize system performance", "...check first").
5. Positive framing only. Never: EXCEPT, NOT, "Which of the following is
   true", "all/none of the above", "select all that apply".
6. At difficulty 3+, at most one plausible detail may be irrelevant to the
   answer (a monthly volume, a count of layouts); the explanation names it as
   noise. Every other detail is context or a constraint. Include 1-2 cues that
   eliminate distractors: "declaratively", "without writing code", "in real
   time", "immediately", "does not need to wait for a response", "with the
   least effort", "out of the box", "temporary", "a single record", "first",
   "most likely", a data volume, a user type, an edition, a security context,
   or an existing relationship (e.g. master-detail stated in sentence one).
7. Neutral, formal corporate-technical register. No exclamation marks,
   filler, humor, urgency adjectives or hints ("cleverly", "simply"). Exact
   feature names as in Salesforce Help and Trailhead.
8. Custom objects and fields by API name (Installation__c, Region__c);
   standard fields by label or API name as the docs do.

The answer
9. The correct answer is the documented, Salesforce-recommended approach for
   exactly what the stem asks, judged only by the stated constraints. Do NOT
   reward unstated considerations (long-term scalability, cleaner design,
   what an experienced implementer would build) unless the stem states them.
16. Solution ladder: when more than one option would work, the correct one is
    the LOWEST rung that fully meets the stated requirement:
    (1) a standard feature or setting built for exactly this purpose
        (validation rule, roll-up summary, assignment rule, duplicate rule,
        component visibility, External ID index, standard agent action);
    (2) declarative automation or configuration (Flow; a before-save / fast
        field update flow for same-record updates; prompt templates);
    (3) code (Apex, LWC, custom API).
    Climb a rung only when the stem states a constraint the lower rung cannot
    meet. Current tools beat legacy ones (Flow over Workflow Rules/Process
    Builder; Agentforce over Einstein Bots).
17. Least privilege: for access questions the correct answer grants the
    narrowest access that meets the requirement (one record > a set of
    records > object-wide; permission set > profile change; read > edit).
18. Sequence questions ("first"): wrong options are real, valid steps that
    come later or matter only in other circumstances. The stem includes the
    fact that rules them out as first (e.g. "the user owns the record" rules
    out sharing).

Options
10. Parallel grammar: all imperative verb phrases ("Create a...",
    "Configure...") OR all noun phrases. Never mix.
11. Similar length: within about 15% of each other. The correct option must
    never be the single longest or the most specific one.
12. Every option is a real Salesforce feature, setting or behavior. Each
    wrong option is wrong for a DIFFERENT one of these reasons (the type
    names are used in distractor_types):
    - "code": code where a lower rung is sufficient;
    - "heavier-tool": a higher declarative rung than needed (Flow where a
      validation rule fits; after-save where before-save fits);
    - "legacy": a legacy or deprecated tool or name;
    - "violates-constraint": breaks a stated constraint (volume, real time,
      edition, relationship, security, user type, "single record");
    - "wrong-purpose": a real feature from the right area that solves a
      different problem;
    - "misstated-behavior": a plausible misstatement of how a feature works;
    - "impossible": sounds like the easy answer but the platform does not
      allow it (e.g. marking the standard Contact Email field Unique); use
      only when the grounding or well-documented behavior supports it;
    - "mislabeled": the right feature paired with the wrong pattern or
      name, or the right pattern with the wrong feature;
    - "expert": technically workable and often better in practice, but more
      than the stem asks for or not the documented approach.
    For scenario questions, include an "expert" or "heavier-tool" distractor
    whenever one exists. Exception: in a single-slot option set (rule 25)
    types may repeat.
13. Multi-select: the stem ends with "Choose N answers."; each correct
    option is correct on its own, not half of one step.
19. No word-matching clues: wrong options reuse the stem's vocabulary as
    much as the correct one does. Absolutes (always, never, only, all) appear
    in no option, or in correct and wrong options alike.
20. Current names: use the product names in the grounding material. Older
    names (Einstein Copilot, Process Builder, Workflow Rules, Data Cloud where
    renamed) appear only in distractors.

22. Troubleshooting structure: state the symptom precisely, then 1-2 facts
    the role "has confirmed" or that are "populated correctly" which rule out
    the most common causes, and where possible a contrast that isolates the
    variable ("Other employees assigned the permission set can update the
    field"; "an opportunity created directly in Closed Won"). A "next"
    question states what was already checked.
23. Disqualifying constraint: at difficulty 3+, scenario questions include one
    requirement that rules out the most obvious answer, often in a second
    "must also" sentence or a stated relationship ("through a lookup
    relationship" rules out a roll-up summary; "records must remain if the
    parent is deleted" rules out master-detail; "two page layouts and three
    record types" rules out page-layout required).
24. No throwaway options: every wrong option is something a partly prepared
    candidate would pick. Never pad with an option that needs no product
    knowledge to dismiss (a "delete" trigger for a create problem, an Export
    operation for an import, an unrelated interface for a test mock).

Options, continued
25. Single-slot option sets are allowed (about 1 question in 5): all options
    share one frame and differ in a single slot ("The business hours
    associated with the case escalation / assignment / response rule.";
    "before / after the record is saved"; "SUM / COUNT / MAX"). Every slot
    value must be a real, plausible choice in that context (rule 24). Set
    option_pattern to "single-slot".

Feedback
14. read_literally: one or two sentences naming the cue word(s) in the stem
    that decide the answer, and why the most tempting wrong option loses
    under a literal reading.
21. When a wrong option would work in practice, the explanation says so
    plainly ("B would also block the save; it loses because..."), naming the
    rule it breaks (ladder, least privilege, sequence, constraint).

Exhibit questions (style "exhibit")
15. A short artifact in "exhibit" (10-25 lines): Apex, SOQL, a formula, a
    validation rule, a flow outline, a prompt template with merge fields,
    agent topic instructions or action list, a field/permission table, a
    JSON payload, an error message or a debug log excerpt. The stem refers to
    it ("Refer to the exhibit."). The question tests interpreting it (what
    happens, what is wrong, what to change), not recalling a definition.

---- END RULES ----

## Proposed JSON additions (v2)
- "exhibit": string, empty unless style is exhibit.
- "read_literally": string (rule 14).
- "distractor_types": one entry per option, same order; "correct" for correct
  options, otherwise a type name from rule 12. Code rejects a question whose
  wrong options repeat a type (unless option_pattern is "single-slot"), or
  whose types are unknown.
- "option_pattern": "parallel" (default) or "single-slot" (rule 25).

## Proposed style mix (per 10 generated questions, every cert)
3 exhibit, 2 by-the-book (ladder / least privilege), 2 troubleshoot
(first / next / verify, rule 22), 1 root cause ("most likely cause" / "what
explains"), 1 requirement with a disqualifying constraint (rule 23), 1 key
consideration. Replaces today's 5 terminology + 3 scenario cycle.

## Exemplar bank candidates
Batch 3 stems 1, 2, 5, 7, 13, 16, 17, 18, 21, 24, 25 (18 and 25 are
Agentforce), with throwaway options rewritten before they go in the bank, so
the bank never teaches weak distractors. Batch 2 items 1-10 as is (options
shuffled at use).

## Proposed code-side checks (not prompt text)
- Length: today `LENGTH_BIAS_MARGIN` = 1.6 (correct options may average 60%
  longer). Tighten: reject when the correct option is the single longest by
  more than 5%, or the average correct/wrong ratio is over 1.15; keep the
  least-biased fallback.
- Answer position: options are already shuffled in code, so the A-bias in the
  examples (all 18 correct answers are A) cannot leak through.
- Rotating exemplars: 2 look-alikes per prompt from an example bank (Custom
  Metadata), positions shuffled, matched to the format's option count where
  possible, labeled "style reference only; do not reuse content".
- Blind check at difficulty 4-5 (APPROVED Dec 2, with Daniel's refinement): a
  second model call sees the stem, exhibit and options (no key) and returns
  JSON {answer, deciding_cue, workable_options, still_tied, reason}.
  - "workable_options" = options that would meet the bare requirement in
    practice. Two or more workable options is EXPECTED and fine: real exams
    ask "which is faster / first / least privilege / simplest" between options
    that all work.
  - Reject only if (a) its answer differs from the key, or (b) still_tied is
    true: two options remain equally correct AFTER applying the stem's
    qualifier and constraints (true ambiguity), or (c) deciding_cue is empty
    (nothing in the stem separates the answer).
  - Bonus signal, logged not enforced: for by-the-book and first-step styles,
    at least one wrong option should be in workable_options (that is the
    expert trap working as intended).
  - Cost: one extra call for difficulty 4-5 questions only.
- Length check (APPROVED): reject when the correct option is the single
  longest by more than 5%, or average correct/wrong ratio over 1.15.
- Exemplar bank (APPROVED): 2 rotating look-alikes per prompt.

## Notes on the source examples (not inserted)
- Batch 1: "single-select always has 4 options" is wrong for 1-of-3 certs;
  examples 6 and 7 have the longest correct answer; "EXCEPT phased out" is
  unverified but kept as good practice; code named but never shown.
- Batch 2 claimed exact length parity, but measured character counts show the
  correct option is longest or tied-longest in 4 of 10 (#1 93 vs 85, #3 90 tie,
  #4 61 three-way tie, #7 87 vs 84). Lesson: enforce length in code, not by
  prompt alone.
- Batch 2 #8: Outbound Messaging is itself listed as a Fire and Forget option
  in Salesforce's Integration Patterns guide; the distractor is wrong only
  because it is labeled "Batch". Good "mislabeled" example.
- Batch 2 #9: the gotcha calls record-type page assignment a Classic mindset;
  it is a Lightning feature. It is wrong because it is a heavier tool keyed to
  Record Type, not the Type field.
- Batch 2 #4: "roughly 10x faster" matches Salesforce's own claim for
  before-save flows.
- Batch 3 strengths (now rules 1, 3, 4, 6, 22-25): impersonal two-paragraph
  setups, "already confirmed" facts, contrasts that isolate the variable,
  constraints in the question sentence ("without changing the
  organization-wide defaults", "through any Salesforce interface"), and a
  second requirement that disqualifies the obvious answer.
- Batch 3 weaknesses: throwaway options in #2 (deleted), #8 (Export), #11
  (approved/rejected records), #12 (inside the loop), #20 (Batchable /
  Queueable mocks), #23 (deleted). These are what rule 24 bans.
- Batch 3 #4 key is doubtful: cases going to the default owner means no entry
  matched, so entry ORDER would not cause it; the new entry's criteria (or
  the web form not using the active assignment rule) would.
- Batch 3 #14: an Assignment element to build the replacement order record
  is also a defensible step, so the two-answer key is not clean. A good case
  for the blind check (still_tied).
- Batch 3 #15 says "Data Cloud"; current name is Data 360 (rule 20).
- Batch 3 #19: optional related records alone shows all accounts; a filter
  for accounts without installations is still needed.
