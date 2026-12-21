# Release notes format

Store one UTF-8 Markdown file per patch at
`release_notes/YYYY/MAJOR/MINOR/PATCH.md`. Use a four-digit year and unpadded
numeric version components. `26.1.0.0` lives at
[`release_notes/2026/1/0/0.md`](../release_notes/2026/1/0/0.md).

Begin each note with YAML front matter between `---` delimiters. Follow it
with a title and two sections named `Summary` and `Details`. Cover changes
since the immediately preceding version, even when that version only reached
staging. Write a short summary and one customer-readable bullet per change.
Show story numbers in plain text and put source references for those changes
in the front matter.

| Field | Format |
| --- | --- |
| `version` | Quoted `YY.MAJOR.MINOR.PATCH` matching the path. |
| `release_date` | Quoted `YYYY-MM-DD` in UTC, or `null` until production. |
| `changes` | List of `{reference, commits}` records. |
| `changes[].reference` | Quoted `Owner/Repo#number` GitHub reference. |
| `changes[].commits` | Full commit SHAs. Use `[]` while commits are pending. |

For a new release, the first successful production deployment record resolves
a null release date. A reader should treat the note as a draft until it has
that evidence. Historical notes can supply a known date directly. The future
Web47Core reader can render the date, version, Summary, and Details and omit
the source reference metadata from the customer view.
