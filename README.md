<div align="center">

# Alderwick · Agent Town

[![Godot 4](https://img.shields.io/badge/Godot-4-478CBF?logo=godot-engine&logoColor=white)](https://godotengine.org/) [![GDScript](https://img.shields.io/badge/Language-GDScript-355570)](https://docs.godotengine.org/)

A town simulation where residents take on tasks with the help of an Orchestrator.

</div>

## Overview

Alderwick combines a town interface with resident agents, task history, tools, and local saved state. Residents can work in their own files folders, and the Orchestrator can coordinate their work.

## Features

- **Always** on an approval card (chat, desk or Needs you) allows that resident to use that one tool without asking again; each use is noted in the field log. Review and revoke these under **Town menu → System → Approvals** (**X** twice revokes one, **C** twice revokes all). Shell, desktop, delete, send, spend, web and browser actions can never be always-allowed. Grants are saved in `user://core-native/grants.json`; an invalid file is left untouched and Always is turned off.
- Residents follow real task state: working at Hall desks, signaling when they need you, and roaming when free.
- Ordinary townsfolk run the lab trades, factory stations, and leisure games.
- Shared walking eases speed, turns smoothly, rounds corners, and makes room for other walkers.

- Home screen with quick actions for starting work, checking live tasks, answering requests, and reviewing results.
- Home's **Next up** recommendation routes you to the most urgent approval, active task, schedule, failure, or task start. Press **N** to open it. The progress card also shows how many routines are scheduled or paused.
- A **Latest result** line on Home shows the most recent finished task (Orchestrator or resident): who, the goal, Finished / Failed with the reason / Cancelled, and how long ago. Choose it, or press **L**, to open the chat where the full answer is. Before anything has finished it says so.
- With two or more tasks running, **Check progress** names who is working (for example "Orchestrator and Mira working") and opens the Orchestrator console with the whole crew board. One running task still opens straight to its desk.
- When a task ends, the field log says where to look: "Mira finished: <goal>. See Home (F2)." or "Mira could not finish <goal>: <reason>. Open Home (F2) to try again." A chat task that finishes without writing an answer says so instead of reporting a failure.
- Live Home totals for daily spending, waiting requests, and saved outputs. Open Home with **F2**, the town menu, or the map's Home button.
- Resident tasks, run history, ratings, and work files.
- Open **Skills** to manage packaged skill preferences; press **L** to browse crew personal skills with owner, description, and instruction preview. Search across owners and skill text with **S**, or clear the search with **C**. Press **X** twice to delete a personal skill, or **A** to choose a resident and review the copy before **A** confirms sharing. Malformed libraries are protected, and sharing never replaces a skill with the same slug.
- Maintain resident memories from the desk's Memory screen: add a player-authored fact with **A**, search with **S**, edit the selected fact with **E**, and forget it with **X** twice to confirm. New facts are added only if capacity remains; changes use bounded, validated atomic saves and unreadable memory files are left untouched.
- Search the Second Brain's proposals and kept facts with **S** across subjects, relations, objects, descriptions, and provenance; press **C** to clear. Keep, edit, discard, mark wrong, and forget still apply to the selected result. Proposal storage is size-bounded, validated, and saved atomically; unreadable data is left untouched and shown in the screen.
- Search run history by task, result, model, date, resident, or output path with **S**; use **C** to clear the search. Press **P** to load a previous task into the matching chat composer without sending it. Use **Research brief**, **Plan and start**, or **Review work** in chat to fill in an editable task prompt. **Save current** stores a named prompt on this PC; choose one later to fill the composer, or delete it after confirmation.
- Run history now keeps a small tool activity receipt for new native runs, including the tool name, whether it finished or was denied, and whether you approved it. Receipts omit tool arguments and returned content, hold at most 32 entries per run, and can be searched with **S**.
- Select a failed or low-rated run in History and press **E** (Learn from this) to ask that resident, once per run, what to do differently. Up to three `LESSON:` proposals wait in the Second Brain for you to Keep or Discard; nothing is kept automatically, and each ask counts toward the daily reading limit and budget caps.
- Search collected channel messages and reply drafts by content, person, channel, or status with **S** in the Inbox; use **C** to clear.
- Search the quest log by title, description, resident, status, step, or evidence with **/**; use **C** to clear the search.
- In Outputs, use **V** or **View file** to open a saved text, document, or image output directly; **Folder** still opens its containing folder.
- Open **Town menu → Work → Resident files** to browse each resident's complete `files/` workspace, including drafts and files that were never registered as outputs. Select text or supported office documents for a bounded preview; **V** opens supported local documents and images. Press **S** on a file to review a copy to another resident at the same relative path; **A** confirms, including any replacement. Symbolic links and paths outside a resident workspace are blocked.
- Search saved files from channels by filename, connector, or size with **S**; **C** clears the filter. Select a file and press **Enter** to copy it to a resident, or **X** twice to delete it.
- Queue follow-up tasks for a busy resident with **Queue** in Town chat. **Queue** on the resident desk or **Q** opens that resident's ordered queue, where you can remove a task, clear the queue after confirmation, or resume a task blocked by current run limits. Queues hold up to 10 tasks per resident and save on this PC; after a restart they stay paused until you press **R** to resume. Alderwick bounds and validates the queue file, saves changes atomically, and leaves unreadable data untouched.
- In Town chat, use **Attach** to copy a local Word, Excel, notebook, text, or supported image file into the selected Orchestrator or resident workspace. Limits match the resident readers: 4 MB for Office documents, 1 MB for images, and 64 KB for text. Alderwick avoids replacing existing files and adds an editable `files/attachments/...` reference to your prompt. The copied file stays in that workspace if you later remove the reference.
- Build a workflow from **Town menu → Work → Workflow builder**. Choose **Research then review**, **Draft then edit**, or compose a custom handoff sequence of up to 20 resident tasks. On review, press **A** to save it under a name on this PC, or **S** to start. Choose **Saved workflows** to review, start, schedule, or delete saved entries; scheduling supports daily local times and intervals from 5 minutes to 7 days, and requires a separate trigger review and **A** confirmation. Deletion requires confirmation. The local library is capped at 20 entries and protected from overwrite if its data cannot be read. Press **I** to import and review a workflow JSON file; imported workflows and schedules require a separate Start or Schedule confirmation. The Orchestrator's schedule rail shows next-run timing or event triggers and the last outcome for completed routines; interrupted routines are labeled for review. Daily resident task schedules show how long remains on the in-game clock until the next run, and record whether the latest launch completed, stopped, or was skipped.
- Search workflow job history with **S** across names, statuses, residents, tasks, results, and notes; **C** clears search. Select a completed or stopped job and press **R** twice to retry the saved sequence from its first step. The retry is revalidated and retains its original input; the confirmation calls out follow-on queues or reply drafts.
- Choose **Review panel** in the Workflow builder to have 2 or 3 residents answer one question alone (Red team, Brainstorm or Decide), read each other's answers, and each end with a VERDICT. The tally and any dissent are saved as `files/panels/panel-<time>.md` in the Orchestrator's folder; progress shows on the review screen.
- A town interface with recruiting, resident growth, and a quest log.
- Optional model providers, connectors, and resident tools.
- Windowed play starts maximized above the Windows taskbar. Display settings also offer fullscreen.
- While the window is in the background, a task that needs approval, finishes or fails flashes the taskbar and plays a soft chime (at most every 20 seconds), and the window title shows how many approvals wait. Settings > Core has "Alert me when away" and "Quiet for 1 hour".
- Town backups and bounded rewind points for resident work files.
- **Hand off** in a resident's chat (shown when the context gauge is high) saves a short note under `files/handoffs/` and starts a fresh conversation that opens with it.
- In **Report → Backups**, use **← / →** to select any saved snapshot and press **R** twice to request its restore at next launch. Alderwick saves a safety copy before applying a restore. Use **I** to import a backup ZIP from another device and **E** to open the local backups folder for copying snapshots between devices. Imports are checked against the restore allow-list and bounded by archive, entry, and expanded-size limits before they are saved.

## Menus and controls

### Omniscio Companion

Open **Town menu → Connect → Companion** to check the optional Omniscio service. The connection starts off each game session; choose **Enable health check** to request public service status, **Refresh** to check again, or **Turn off** to stop. It shows the five most recent status updates for the current session. It does not save credentials or change town data. When Omniscio is offline, the screen reports that it is unavailable.

Every menu follows the same layout: one highlighted main action, related actions in labelled groups, a keyboard shortcut badge on each row, and **Esc** to go back one level.

| Screen | Layout |
| --- | --- |
| Title and Pause | Vertical lists grouped as Play/Town/System or Town/Game. Quit and Save & quit sit apart from the rest. Use the arrow keys or Tab, then Enter. |
| Settings | Display, Movement, Audio, Core and AI connection tabs, with on/off pills and sliders. |
| Town menu | A compact launcher at the top right that opens a grouped panel: Explore, Crew, Work, Connect and System. **Esc** closes it before opening Pause. |
| Crew rail | Shows working residents and residents who need you, each with Allow/Deny where needed. Idle residents fold into one "+N idle" row. |
| Orchestrator | A command column on the left (Crew, Town tools, Orchestrator, Settings), the conversation in the middle with one **Message** button, and the crew board on the right. |
| Resident desk | Chat and Steer, a **Tab** Tools popover (Helpers, Memory, History, Model, Engine), Previous/Next in the header, and Cancel task inside the task card. |
| Reader screens | A list on the left and details on the right, one main action, a few secondary actions, and **More** for the rest. |

## Tech stack

| Component | Technology |
| --- | --- |
| Game engine | Godot 4 |
| Game and application logic | GDScript |
| Windows rendering | Forward+ and Direct3D 12 |
| Saved state | Godot user data directory |

## Project structure

| Path | Purpose |
| --- | --- |
| `Town.tscn`, `town.gd` | Main scene and town interface |
| `modules/screens/` | Full-screen panels and their controls |
| `resident_tasks.gd` | Resident task and run orchestration |
| `native_tools.gd`, `file_tools.gd` | Resident tools and workspace access |
| `town_backup.gd`, `checkpoints.gd` | Town backups and work-file rewind points |
| `art/` | Game artwork and assets |

## Getting started

### Prerequisites

Install Godot 4 with Forward+ support. On Windows, the project is configured to use Direct3D 12. Model-backed tasks require a configured provider or compatible relay.

### Open and run

1. Open `project.godot` in the Godot project manager.
2. Run the main scene from the editor.
3. Complete the in-game setup and configure an AI provider in Settings when needed.

The game keeps its settings and town data in Godot's user data directory. Provider credentials are configured in the game; do not commit them to the project.

### Build

Build with `work\build.ps1`. Do not use `--export-release`: it replaces the raw `art/` images with imported textures, `surfaces.gd` can no longer read them, and the town renders flat and untextured. Keep the renderer set to Forward+ and the Windows rendering driver set to Direct3D 12.

### Home screen check

Run `tests/home_screen_test.gd` with Godot's `--headless --path . --script` options and `APPDATA` pointing to an isolated folder named `home-test-data`. The check uses fixture data and makes no model requests. It covers navigation, output filters, live counts, card layout at three window sizes, the Latest result line (goal, outcome words, age, where it opens), the multi-task progress card and its crew console, and the wording of the field-log finish and failure messages.
