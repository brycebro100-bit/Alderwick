<div align="center">

# Alderwick · Agent Town

[![Godot 4](https://img.shields.io/badge/Godot-4-478CBF?logo=godot-engine&logoColor=white)](https://godotengine.org/) [![GDScript](https://img.shields.io/badge/Language-GDScript-355570)](https://docs.godotengine.org/)

A town simulation where residents take on tasks with the help of an Orchestrator.

</div>

## Overview

Alderwick combines a town interface with resident agents, task history, tools, and local saved state. Residents can work in their own files folders, and the Orchestrator can coordinate their work.

## Features

- Residents follow real task state: working at Hall desks, signaling when they need you, and roaming when free.
- Ordinary townsfolk run the lab trades, factory stations, and leisure games.
- Shared walking eases speed, turns smoothly, rounds corners, and makes room for other walkers.

- Home screen with quick actions for starting work, checking live tasks, answering requests, and reviewing results.
- A **Latest result** line on Home shows the most recent finished task (Orchestrator or resident): who, the goal, Finished / Failed with the reason / Cancelled, and how long ago. Choose it, or press **L**, to open the chat where the full answer is. Before anything has finished it says so.
- With two or more tasks running, **Check progress** names who is working (for example "Orchestrator and Mira working") and opens the Orchestrator console with the whole crew board. One running task still opens straight to its desk.
- When a task ends, the field log says where to look: "Mira finished: <goal>. See Home (F2)." or "Mira could not finish <goal>: <reason>. Open Home (F2) to try again." A chat task that finishes without writing an answer says so instead of reporting a failure.
- Live Home totals for daily spending, waiting requests, and saved outputs. Open Home with **F2**, the town menu, or the map's Home button.
- Resident tasks, run history, ratings, and work files.
- A town interface with recruiting, resident growth, and a quest log.
- Optional model providers, connectors, and resident tools.
- Windowed play starts maximized above the Windows taskbar. Display settings also offer fullscreen.
- Town backups and bounded rewind points for resident work files.

## Menus and controls

### Omniscio Companion

Open **Town menu → Connect → Companion** to check the optional Omniscio service. The connection starts off each game session; choose **Enable health check** to request public service status, **Refresh** to check again, or **Turn off** to stop. It does not save credentials or change town data. When Omniscio is offline, the screen reports that it is unavailable.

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

Install the Godot 4.7.2 export templates, then build the 64-bit Windows release from the project root:

```powershell
godot --headless --path . --export-release "Windows Desktop" ..\Alderwick.exe
```

The `Windows Desktop` preset embeds the project data in the executable. Keep the renderer set to Forward+ and the Windows rendering driver set to Direct3D 12.

### Home screen check

Run `tests/home_screen_test.gd` with Godot's `--headless --path . --script` options and `APPDATA` pointing to an isolated folder named `home-test-data`. The check uses fixture data and makes no model requests. It covers navigation, output filters, live counts, card layout at three window sizes, the Latest result line (goal, outcome words, age, where it opens), the multi-task progress card and its crew console, and the wording of the field-log finish and failure messages.
