# Alderwick vs StarNet vs Omniscio — feature comparison (Dec 4)

StarNet = the agent-orchestration app Alderwick imitates (`work/star-net-reference-from-earlier-build/sidecar`).
Omniscio = the dashboard that supervises many concurrent agent sessions.
Status is for Alderwick before this wave. "Wave" says which build wave closes the gap.

| Area | StarNet | Omniscio | Alderwick before | Wave |
|---|---|---|---|---|
| Approvals / standing grants | permgrants.js | inbox approvals | Has (Always-allow, Approvals screen) | done |
| Learn from failures | reflect.js, verdictreview.js | agent-friction | Partial: manual "Learn from this" (E) | 3 — auto-learn on rated/failed runs, skill drafts |
| Context handoff | — | session handoff | Has | done |
| Review panel / second opinion | — | panels | Has | done |
| Scheduling / crons / alarms | cron.js, cron-driver.js | cron, alarms | Has (wall_schedules, native_schedule) | done |
| Multi-agent workflows | teams.js | missions | Has (workflow builder, queues, panel) | done |
| **Completion evidence** ("done" is checked by the host, not the model's word) | task-postconditions.js, completion-evidence.js | agent tasks closed with proof | Missing | 1 |
| **Loop-breaker / stuck detection** | loop-breaker.js, recovery-policy.js | — | Partial: only identical-call repeats caught | 1 |
| **Goal auto-advance** (plan step moves when its quests finish) | goal-advance.js | session goal | Partial: quests bound to steps, progress never moves | 1 |
| **Unattended work folded into one return report** | away-briefing.js | inbox overseer pass | Partial: briefing misses schedules/queues/night shift | 1 |
| **Acting night shift** (autonomy dial Off/Draft/Act) | nightshift.js, autonomy-ledger.js | away-mode | Partial: drafts only | 1 |
| **Needs-you snooze + suppression rules** | — | inbox snooze, suppression rules | Partial: dismiss only | 1 |
| **Agent-to-agent messages** | crew-call.js | cross-session messaging, boards | Partial: one-way delegate only | 2 |
| **Event rules** (on fail / on done / budget %) | hooks.js | automations, recipes | Partial: time/folder/webhook triggers only | 2 |
| **Self-wake** ("check back in N min") | — | wake schedules | Partial | 2 |
| **Drips** (one queued item every N hours) | — | drips | Partial: queues run back-to-back | 2 |
| **Pause / snooze / archive a resident** | — | pause/snooze/archive sessions | Missing | 2 |
| **Status cards + persistent task list per resident** | — | cards, agent tasks | Partial: in-memory checklist | 2 |
| **Global search** | threadmine.js, queryspine.js | search sessions | Partial: per-screen S only | 2 |
| **Usage dashboard** (per resident/day, 80% cap alert) | spend.js | usage stats | Partial: totals only | 3 |
| **Missions** (goal + lead + crew + shared docs) | teams.js | missions/overseer | Partial: delegate_many + loops | 3 |
| Plugins / hooks marketplace | plugins.js | plugin marketplace | Missing | skipped: new dependency surface |
