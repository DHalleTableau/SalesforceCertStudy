// Add (or refresh) Salesforce Certified AIforce Foundations, announced Dec 1, 2026.
// Run from the salesforce/ folder:
//   sf apex run --file scripts/apex/add_aiforce_foundations.apex --target-org certstudy
// Safe to re-run: it updates the cert if it already exists and adds the study resources only once.
// Exam details come from a launch article (salesforcetime.com, Dec 1, 2026) because the official guide page was not readable
// when this was written. Verify against https://help.salesforce.com/s/articleView?id=005465418&type=1 and re-run if different.
String name = 'Salesforce Certified AIforce Foundations';
String guideUrl = 'https://help.salesforce.com/s/articleView?id=005465418&type=1';
String trailUrl = 'https://trailhead.salesforce.com/content/learn/trails/prepare-for-your-salesforce-certified-aiforce-foundations-certification';
String content = 'Salesforce Certified AIforce Foundations: study outline (compiled from the official Trailhead preparation trail; verify against the official exam guide).\n\nExam format (from the launch announcement; confirm in the official guide): 40 multiple-choice questions plus up to 5 unscored questions, 70 minutes, passing score 65%. The certification validates foundational knowledge of Salesforce\'s AI ecosystem, headless capabilities and AI-powered experiences, with emphasis on trusted AI, security, governance, productivity and business value.\n\nExam sections and weights (from the launch announcement): AIforce and Headless Toolkit 34%; Slack 22%; Agentforce Coworker 21%; AI Skills 23%.\n\nSECTION: AIforce and Headless Toolkit. Salesforce is moving toward a connected, headless, agentic architecture. People and AI agents no longer need the traditional browser interface: they reach Salesforce data, actions and AI through MCP (Model Context Protocol), APIs, CLIs and Skills. Trail modules: Introduction to AIforce (build on Salesforce any way you want, no browser required); Salesforce Headless Toolkit (how MCP, APIs, CLIs and Skills drive the Salesforce headless strategy); Data Foundation for Headless Functionality (ground Salesforce data for headless agents and tools); Secure and Trusted Headless Foundation (maintain trust, security and governance standards across headless capabilities); Headless Experience Layer Basics (HXL lets you build a UI widget once and deploy it everywhere). Use-case modules: Actionable Headless Use Cases (let a team access Salesforce intelligence in their own apps without logging into a browser); Use a Conversation to Build an Agent (developers and anyone else can build headlessly); Agentic Sales Cycle Powered by Headless; Headless Data Analytics (connect trusted, real-time analytics to AI agents using Tableau Next MCP); Headless Marketing Fundamentals.\n\nSECTION: Slack. Slack connects users with Salesforce data, actions and AI agents. Trail modules: Slackbot: Quick Look (a personal AI agent that helps you work smarter); Quick Start: Slackbot for Sales Planning (enable Slackbot to support deals by connecting CRM data to Slack); Slack AI (purpose-built AI across generative tools, automation and agents in Slack); Slack Code: Quick Look (teams and AI agents build software together in Slack). Articles: Guide to Model Context Protocol in Slack (use the Slack MCP server to connect AI tools to Slack, or set Slackbot up as an MCP client); Connect Slackbot to Other Apps with MCP (take actions in those apps directly from Slack). Salesforce Hosted MCP Servers connect Slackbot to Salesforce: an admin connects the Salesforce org to Slack, then adds a standard or custom MCP server in the Slack admin settings and chooses who can use it; user authentication uses the existing Slack to Salesforce account mapping, and field-level security, object permissions and sharing rules are enforced per user.\n\nSECTION: Agentforce Coworker. An AI teammate in Salesforce that brings together the context of the business and helps turn it into action, connecting work tools into one conversational interface. Trail content: Agentforce Coworker: Meet Your New AI Teammate (video); Quick Start: Agentforce Coworker (capabilities, setup, data sources and security); the Agentforce Coworker developer guide.\n\nSECTION: AI Skills. AI assistants use skills to perform business tasks. Skills are packaged instructions that tell an assistant how to carry out a repeatable task, and they work together with MCP tools that give the assistant access to systems and data.\n\nCross-cutting themes: trusted AI experiences, security, governance, productivity and business value; permissions are enforced per user (field-level security, object permissions, sharing rules), actions that change data need user confirmation, and administrators control which servers and tools are available and to whom.\n';

List<Map<String, Object>> doms = new List<Map<String, Object>>{
    new Map<String, Object>{ 'name' => 'AIforce and Headless Toolkit', 'weight_pct' => 34 },
    new Map<String, Object>{ 'name' => 'Slack', 'weight_pct' => 22 },
    new Map<String, Object>{ 'name' => 'Agentforce Coworker', 'weight_pct' => 21 },
    new Map<String, Object>{ 'name' => 'AI Skills', 'weight_pct' => 23 }
};

List<Cert__c> found = [SELECT Id FROM Cert__c WHERE Cert_Code__c = :name LIMIT 1];
Cert__c c = found.isEmpty() ? new Cert__c(Name = name, Cert_Code__c = name) : found[0];
c.Domains_JSON__c = JSON.serialize(doms);
c.Duration_Min__c = 70;
c.Num_Questions__c = 40;
c.Passing_Score__c = 65;
c.Format_Mix__c = '1of3';   // assumed, like the other Foundations exams; change if the real exam differs
c.Overview_Derived_At__c = DateTime.now();  // official values above, so skip the AI derivation
upsert c;

Set<String> haveUrls = new Set<String>();
for (Cert_Resource__c r : [SELECT URL__c FROM Cert_Resource__c WHERE Cert__c = :c.Id]) haveUrls.add(r.URL__c);
List<Cert_Resource__c> toAdd = new List<Cert_Resource__c>();
if (!haveUrls.contains(guideUrl)) toAdd.add(new Cert_Resource__c(Cert__c = c.Id, Role__c = 'Primary', URL__c = guideUrl, Content__c = content));
if (!haveUrls.contains(trailUrl)) toAdd.add(new Cert_Resource__c(Cert__c = c.Id, Role__c = 'Additional', URL__c = trailUrl, Content__c = 'Official Trailhead preparation trail for the Salesforce Certified AIforce Foundations exam (about 6 hours 19 minutes). Modules: Explore the Exam Overview; Build with the Headless Toolkit; Explore Headless Use Cases; Work Smarter with Slack AI and Slackbot; Put Agentforce Coworker to Work.'));
if (!toAdd.isEmpty()) insert toAdd;
System.debug('AIforce Foundations cert ' + c.Id + ' ready; resources added: ' + toAdd.size());
