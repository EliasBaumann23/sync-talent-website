# Privacy Notice: format and deployment of the approved texts

No notice text exists in the project. The registry is empty and the application form cannot open without an approved,
published version. I do not write or adapt legal text.

## 1. What I need from you

For **each** language (English and Spanish), one plain-text or Word file with the final approved wording, plus:

| Item | Format | Example |
| --- | --- | --- |
| Version | letters, digits, dot, hyphen; the same in both languages | `2027-01` |
| Effective date | a calendar date; the notice applies from 00:00 in Mexico City on that day | `2027-02-01` |
| Text | headings and paragraphs; lists allowed; no images | |
| Additional optional consents, if the notice introduces any | one sentence each, per language | |

The text must say, because the system does it: retention periods (recruitment and future opportunities, in months),
that backups keep data up to 35 days after erasure, the email provider and backup provider with their countries, and
how to withdraw consent or request erasure.

## 2. How a version takes effect
1. I add the two texts, exactly as supplied, to `src/lib/careers/privacy-notices.ts` (one entry per language). A published version is never edited: a change of wording is a new version.
2. The site is published. `/careers/privacy` shows the version in force for the chosen language.
3. `bun scripts/careers/privacy-notice.ts` prints the checksum of each text and the statement that registers the version in the database. That statement is executed with your authorization.
4. From then on the application service names that version; the form opens only if the published text has the same checksum, and every consent record stores the version.

## 3. Changing the notice later
A new version with a later effective date is published and registered the same way. Until its date the old one stays
in force. A candidate who has the form open when the version changes is asked to read and accept the new one.
Existing consent records keep the version they were given under.
