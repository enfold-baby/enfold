# Care history in CSV

Implemented 18 December 2026 in English and Romanian. Awaiting API deployment and a new app release.

Open **Settings → Care history (CSV)** or **Setări → Jurnal de îngrijire (CSV)**. The existing seven-day visit PDF is still available in Settings.

## Export

Choose all history, the last seven or thirty calendar days including today, or an inclusive date range. The file contains completed care entries stored on this device for the current baby, ordered by logged time. Sleep counts on the day the baby woke up. Active sleep, running and paused nursing, deleted entries, growth, pregnancy, profile details and caregiver identities are excluded.

The system file picker asks where to save the CSV. The file is plain text. Notes, medication details and other columns may contain private information. Choose a trusted destination. Enfold prefixes potential spreadsheet formulas with an apostrophe and removes this escape on import.

## Import

Save a blank template for the current language, or use a previous Enfold export. Either language works in either UI. Use the template to adapt data from another tracker. Enfold reads the chosen document locally. It shows row numbers, new entries, duplicates and invalid rows with reasons. Cancel to leave history unchanged. Confirm to add just the new entries.

- Use UTF-8 and a comma or semicolon delimiter. The limit is 20,000 data rows and 8 MiB. Quote fields containing delimiters, line breaks or double quotes. Double any quote inside a quoted field.
- The first row contains column titles. Use English or Romanian titles or the field names below. Include `type` and `occurred_at`. Each data row needs as many fields as the header. Leave unused cells empty.
- Exports use ISO 8601 in UTC. An input like `2026-03-26 14:30` uses the device’s local time. An explicit offset or `Z` identifies an instant. Volumes use whole millilitres, even when the app displays fluid ounces.
- Leave `entry_key` blank for new rows. This opaque key helps identify a previous export after edits. An import never updates an existing entry by key. The app also checks normalized content against local history, recent deletions and earlier rows in the file. Two identical entries at the same second can match.
- Use `note` for text. For the other columns, either language’s labels or the codes below work.

| Type in English and Romanian | Fields |
|---|---|
| Feed / Masă | `feed_mode` accepts `breast`, `formula` or `bottle`. Use `bottle_ml` for volume and `duration_minutes` for duration. For breast milk, `breast_delivery` accepts `direct` or `pumped`, and `breast_side` accepts `left`, `right` or `both`. Keep `left_ms`, `right_ms` and `last_side` together for completed timers. |
| Diaper / Scutec | `wet` and `dirty` use 1 for yes and 0 for no. Optional `stool_consistency` accepts `normal`, `soft`, `hard` or `loose`. |
| Sleep / Somn | Use the wake time for `occurred_at`. Provide `sleep_start` or `duration_minutes`. If present, `sleep_end` must match the wake time. |
| Meds / Medicație | Include `medication_name`. Optional `medication_category` accepts `vitamin`, `supplement` or `medication`. Use `medication_dose` for the dose. |
| Pump / Muls | `bottle_ml`, `breast_side` and `duration_minutes`. |
| Tummy / Burtică | Positive `duration_minutes`. |
| Solids / Alimente | Include `food` with the food or dish name. Optional `allergens` accepts tags separated by a vertical bar, for example `Milk&#124;Egg` or `Lapte&#124;Ou`. For `observation` use the localized choice or `unrecorded`, `noneNoticed` or `possibleReaction`. |

The 23-column template includes three [meal fields](./SOLIDS.md). Earlier files without these columns still work for the original six activities.

A small Romanian example using the same column titles as the template follows.

```csv
Tip,Data și ora,Volum (ml),Tip masă,Ud,Notiță
Masă,2026-03-26 14:30,90,Formulă,,
Scutec,2026-03-26 15:10,,,1,"După somn, acasă"
```

## Sync

Import checks the account, baby and duplicates again inside a single local transaction. Only rows marked new at review can be inserted. A signed-in caregiver’s pending imports sync through `POST /v1/care-events/import` in batches of up to 50. The API checks family and child access and skips existing IDs on replay. The API receives structured entries, with no file attachment or per-row partner push. The local queue survives connection loss. Ordinary writes take priority. No schema migration is required.

## Release checks

1. Deploy the batch API before distributing the mobile build. Verify authenticated replay, family isolation, no per-entry pushes and continued sync with build 30.
2. On physical Android and iOS devices, save, cancel and reopen files in local and cloud document providers. Try a Romanian export in English and the reverse. Check the custom range across local midnight.
3. Confirm while offline, restart, reconnect and check the linked caregiver’s history. Edit an entry during sync and re-import the file. Verify that neither an edit nor a recent deletion is undone.
