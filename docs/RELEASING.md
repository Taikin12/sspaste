# Releasing SS Paste

Releases are batched: commit freely on `main`, and publish a version only when
enough changes have accumulated.

## Everyday work

- Commit to `main` as usual. Do **not** bump `version` in `gradle.properties`
  and do not create tags for uncommitted work-in-progress.
- To test in-game before a release, grab the artifact from the `build`
  workflow (GitHub Actions → build → artifacts) and drop the jar into Prism.
  That workflow runs on every push and needs no tag.

## Publishing a release

```bash
scripts/release.sh 3.6.0 "$(cat <<'EOF'
- Fixed ...
- Added ...
EOF
)"
```

The script:

1. checks out state (must be `main`, clean tree, tag not taken)
2. bumps `gradle.properties`, builds, commits `SS Paste <version>`, tags and
   pushes
3. waits for the GitHub `release` workflow (retries once on Maven Central
   429 rate limits) and downloads the jar that CI produced
4. uploads that exact jar to Modrinth as `listed` with dependencies
5. uploads it to CurseForge and sets project relations
6. refreshes the `/dl/` mirror and removes older jars

## Configuration

Credentials and IDs live in `~/.config/sspaste/release.env` (mode 600):

| key | meaning |
| --- | --- |
| `MODRINTH_TOKEN_FILE` | file holding the Modrinth PAT |
| `MODRINTH_PROJECT` | Modrinth project id or slug |
| `MR_REQUIRED` / `MR_OPTIONAL` | Modrinth dependency project ids |
| `CF_PROJECT_ID` | numeric CurseForge project id |
| `CF_TOKEN` | CurseForge author API token |
| `CF_GAME_VERSION_IDS` | CurseForge game version ids (MC, Client, loaders) |
| `CF_GAME_VERSION_NAMES` | matching display names |
| `CF_REQUIRED` / `CF_OPTIONAL` | CurseForge dependency slugs |
| `DOWNLOADS_DIR` | directory served at `/dl/` |

## Notes

- CurseForge project metadata (description, icon, licence, listing) cannot be
  changed through its API; edit those on the website.
- Modrinth accepts a licence and description via API, but older versions can be
  archived with `PATCH /v2/version/<id>` and `{"status": "archived"}`.
