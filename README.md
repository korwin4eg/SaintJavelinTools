# Saint Javelin Tools

Guild companion addon for **World of Warcraft: Forever** (1.60.1, Interface 16001), made for the Saint Javelin guild.

- Guild roster with main and second specs
- Guild chat history kept between sessions, copy mode
- Events with an in-addon calendar and raid signups by role and spec
- Guild recipe book: BiS items, enchants, potions, flasks, reagents, auction house search
- Guildmates on the world map

The addon interface is in Ukrainian; game data is in English.

## Install
Through the CurseForge app (game version WoW Forever), or unpack the release zip into
`World of Warcraft\_forever_\Interface\AddOns`.

## Releasing a new version
Changes collect under `## Unreleased` at the top of `CHANGELOG.md` and can be pushed to `main`
any number of times: nothing is released while the newest numbered heading is already released.

To release:
1. Rename `## Unreleased` to the new version, for example `## 0.6.4`.
2. Push to `main`.
3. GitHub Actions sees a version without a release, tags the commit, packages the addon and
   uploads it to CurseForge and GitHub Releases. The end of the packager's log is posted on the
   commit as the "release log" check.

Requires the repository secret `CF_API_KEY` (a CurseForge API token) and
`## X-Curse-Project-ID` in `SaintJavelinTools.toc`.
