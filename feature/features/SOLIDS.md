# Solids and allergen tracking

Implemented on 19 December 2026 in English and Romanian. The API went live on 20 December 2026. Awaiting physical device checks and app release.

## Using the diary

- Open **Solids & allergens** on Today, **Logs → Solids** or **Jurnal → Alimente**. Tap **+** to add a meal. The main Add sheet also offers **Solids** / **Alimente**.
- Enter a food or dish and the time. A recent food fills the name only. Check the ingredients for this meal and select any relevant allergen groups. Use the note for other ingredients, amount, preparation or timing.
- The observation starts at **Not recorded** / **Fără observații**. **No reaction noticed** / **Nu am observat nicio reacție** is a separate choice. **Possible reaction** / **Reacție posibilă** applies to the whole meal. Enfold makes no diagnosis and assigns no safety or allergy status to ingredients.
- Tap Foods or Allergens to see counts and the first and last logged dates. Tap a row to filter history. Search accepts Romanian with or without diacritics. Select Possible reactions to narrow the results. Tap a meal to edit or delete it.
- Ingredients are tagged manually. The categories follow the [European Food Safety Authority’s Romanian list](https://www.efsa.europa.eu/ro/safe2eat/food-allergens). A missing tag means only that no one recorded it.

## Storage and sync

- The local care row uses type `solids`. The `meal` object in `details` contains `food`, `allergens` and `observation`. Free text stays in the language entered. Stable codes keep tags and observations readable across app languages.
- The diary groups names by case and whitespace. It reads active rows for the selected child and recalculates counts after edits, deletion, restore or partner sync. No second database or migration is needed for solids.
- The first diary visit requests older care history when it has not already been synced for the account in this session. Pull down to refresh full history. The normal partner sync handles recent meals.
- Updated clients request `include_solids=true`. The API omits meals for older clients, validates meal details on create, edit and batch import, and uses the existing family access checks. Meals generate no extra push alerts.
- Timeline, Trends and handover track meals separately from milk feeds. The visit PDF includes meal details in its entries. [CSV](./CSV.md) supports English and Romanian meals, tags and observations.

## Release checks

- [x] Deploy the care, child profile and CSV APIs after migration 0007.
- [ ] Check mixed client versions on physical phones.
- [ ] On two physical phones, log offline, reconnect, add a partner observation, switch babies and confirm edits, deletion and restore affect only the intended child.
- [ ] Review long labels and notes in both languages and both themes. Verify the visit PDF and an English to Romanian CSV round trip.
- [ ] Verify public availability on both stores before moving the feature to Shipped.
