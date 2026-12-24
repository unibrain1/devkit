# IDs: stored doc IDs of UniBrain notes

`read_note`, `append_note` and `edit_note` need a docId. Use the IDs in
this file. Then a command does not call `list_notes` or `search_notes` to
find these notes.

The IDs give no access without the vault owner's Baalda sign-in.

## Vault

| Name | ID |
|---|---|
| UniBrain (vaultId) | `a73c9265-4180-499a-9f0d-e16329e13ac5` |
| `Daily/` (folderId) | `ee07ff9a-0d6d-4ea3-a227-1c899b705da4` |

## Fixed notes

| Note | docId |
|---|---|
| `Projects/In progress.md` | `c1584dbc-ad23-47ce-872b-bbde64ce19c5` |
| `Inbox/Open questions.md` | `799e0a64-741d-4576-b67b-ebc60c546737` |
| `Vault lock.md` | `fb02b035-3c1d-4510-a128-20a809db4d4d` |
| `Daily/AGENTS.md` | `402107b7-c9cd-48cc-ab63-18ef267d4568` |
| `Archive/Resume prompts/AGENTS.md` | `963f3dfe-1956-492e-8501-c9113be49b2c` |

## Hubs

| Hub | Path | docId |
|---|---|---|
| Burgess | `Projects/Client Sites/Burgess.md` | `c733aea5-20c7-4c6f-a00b-10226d80bbbd` |
| Client Sites | `Projects/Client Sites/Client Sites.md` | `d166132d-2fca-4f6d-a41d-e00e61ef7454` |
| Columbia Cascade | `Projects/Client Sites/Columbia Cascade.md` | `d8e8191d-bfa1-40b8-8114-45470849e852` |
| Coontz Film | `Projects/Coontz Film/Coontz Film.md` | `4c15d846-9529-4785-820b-121a360282bf` |
| Devkit | `Projects/Devkit/Devkit.md` | `176de3a6-ad06-4d3a-ad7d-d915e352c43b` |
| DryFire Timer | `Projects/DryFire Timer/DryFire Timer.md` | `50e2519a-ccfc-4396-a51e-a427e47cf518` |
| Elan Registry | `Projects/Elan Registry/Elan Registry.md` | `495f177b-4e78-4814-b957-0c0371350228` |
| GitHub Dashboard | `Projects/GitHub Dashboard/GitHub Dashboard.md` | `9ccf7d5b-8a17-4905-b421-669f00a8258a` |
| HomeLab | `Projects/HomeLab/HomeLab.md` | `d4e9e471-9fca-42b4-a445-85437ae91f62` |
| MyGunLog | `Projects/MyGunLog/MyGunLog.md` | `1b4ba857-924b-4a8f-afbf-3acbe4f40dc5` |
| Small Tools | `Projects/Small Tools/Small Tools.md` | `39da425c-7cf5-43d7-b33b-946f859542dd` |
| The Sommelier | `Projects/The Sommelier/The Sommelier.md` | `0cbcebd1-73ba-4f2f-ab93-1a0d3cdc8c77` |
| UniBrain UI | `Projects/UniBrain UI/UniBrain UI.md` | `c1ad74e7-28b6-4c19-85a6-2ef1ab09469d` |
| Home Assistant | `Areas/Home & HomeLab/Home Assistant.md` | `b59d5bee-93e2-42f8-9d34-584d7f684e70` |
| Trips | `Areas/Travel & Camping/Trips.md` | `5537d811-e9ea-4d47-b21d-bd167cc68054` |
| USPSA | `Areas/Shooting/USPSA.md` | `e4b10fda-ac1a-42c3-863f-586fe241b482` |

## Find a note

1. Use a docId that this session already has, for example from a pickup or
   an earlier write.
2. If not, use the docId in this file.
3. If not, call `search_notes` one time. If the note is a hub, tell the user
   to add its docId to this file.

## Change this file

A docId does not change when a note moves or gets a new name. Add a row
when a new hub starts. Remove a row when its note is deleted.
