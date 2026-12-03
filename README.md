<div align="center">

# Alderwick · Agent Town

[![Godot 4](https://img.shields.io/badge/Godot-4-478CBF?logo=godot-engine&logoColor=white)](https://godotengine.org/) [![GDScript](https://img.shields.io/badge/Language-GDScript-355570)](https://docs.godotengine.org/)

A town simulation where residents take on tasks with the help of an Orchestrator.

</div>

## Overview

Alderwick combines a town interface with resident agents, task history, tools, and local saved state. Residents can work in their own files folders, and the Orchestrator can coordinate their work.

## Features

- Home screen with quick actions for starting work, checking live tasks, answering requests, and reviewing results.
- Live Home totals for daily spending, waiting requests, and saved outputs. Open Home with **F2**, the town menu, or the map's Home button.
- Resident tasks, run history, ratings, and work files.
- A town interface with recruiting, resident growth, and a quest log.
- Optional model providers, connectors, and resident tools.
- Town backups and bounded rewind points for resident work files.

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

Use the team's Godot export and packaging workflow for releases. Keep the renderer set to Forward+ and the Windows rendering driver set to Direct3D 12.

### Home screen check

Run `tests/home_screen_test.gd` with Godot's `--headless --path . --script` options and `APPDATA` pointing to an isolated folder named `home-test-data`. The check uses fixture data and makes no model requests. It covers navigation, output filters, live counts, and card layout at three window sizes.
