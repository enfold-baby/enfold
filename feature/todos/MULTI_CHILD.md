# Multiple babies and twins

Implemented in English and Romanian on 18 December 2026. Migration 0007 and the API went live on 20 December 2026. Awaiting device checks and app release.

## Using profiles

1. Tap the name or Enfold at the top of Today, or open Settings. Choose **Add a baby** / **Adaugă un copil**.
2. Enter a name or nickname. The birth date and premature birth setting are optional. If the selected child has a birth date, the twin shortcut copies that date only.
3. Save to switch to the new baby. The picker shows running sleep and nursing timers. Logs and Growth also let you switch when you have more than one profile.

Each caregiver chooses a baby independently on their device. Changes to a shared profile sync to the family. The selected baby determines logging, handover, history, Trends, Timeline, growth, milestones, PDF and CSV. Medication reminders can run for all profiles and record doses against the original baby. Pregnancy remains separate.

Home screen logging shortcuts ask which baby when the family has several profiles. Lock screen timers follow the selected baby and omit personal details. Stale controls cannot change another baby’s timer.

## Data and compatibility

- Drift v17 keeps the existing profile, ID and history. It stores the local selection in `app_settings.active_baby_id`. Each profile has a separate server link and pending edit flag.
- New clients request siblings through `GET /v1/children?include_siblings=true`. The default response hides newly added siblings from older builds that combine all returned histories.
- Primary creation serializes concurrent requests for the same family. Additional profiles use a stable, family-specific ID so retries are safe. Twins are never matched by birthday or name.
- The first care pull for a newly discovered sibling reads full history. Confirmed event and measurement IDs move legacy rows to the correct baby before deletion reconciliation. Milestones use the child and milestone key together.
- Joining a different family from a phone with multiple profiles asks before replacing local child data. To share the existing profiles, invite the other caregiver. Export important local history before changing families.

## Release checks

- [x] Apply Alembic `20261218_0007` and deploy the updated child and CSV APIs.
- [ ] Verify the original client sees no newly added siblings.
- [ ] Upgrade a populated build 30 install on each platform. Check name, birthday, prior logs, measurements and an active sleep. Relaunch with a sibling selected.
- [ ] Add twins with the same birthday, then switch independently on two physical phones. Check offline logging, simultaneous timers, edits, Undo, dose notifications, widget shortcuts and reconnecting after an interrupted sync.
- [ ] Verify Trends, Timeline, handover and each export against separate histories. Test a partner joining, cancelling a family change and leaving a family. Review English and Romanian at large text sizes.
- [ ] Verify store availability before moving this item to Shipped.
